local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local Act = require("bot.act")

local Bot = {}

Bot.MODULE_FILES = {
    "clear", "loot", "chests", "shrines", "strongbox", "essence", "breach", "ritual", "abyss", "delirium",
    "exiles", "monoliths", "remnants", "doors", "transitions", "checkpoints", "wildwood", "vaal", "revive",
    "vendor", "stash", "device",
}

Bot.STRATEGIES = {
    {
        name = "AlchAndGo",
        text = "Goes for the map boss, fights what is close to the way and leaves. Explores only to find the boss. Fast maps.",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 0, true
            c.clearing.kill_nearby, c.clearing.time_limit = true, 10
        end,
    },
    {
        name = "FullClear",
        text = "Explores almost the whole map and kills everything on the way. Slower, more loot.",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 90, true
            c.clearing.kill_nearby, c.clearing.nearby_distance, c.clearing.time_limit = true, 60, 20
        end,
    },
    {
        name = "BossRusher",
        text = "Goes for the map objectives and the boss, skips packs that are not in the way.",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 0, false
            c.clearing.kill_nearby, c.clearing.nearby_distance, c.clearing.time_limit = true, 15, 8
        end,
    },
    {
        name = "ContentFarmer",
        text = "Runs every league mechanic it finds (Breach, Ritual, Abyss, Delirium, Essences, Strongboxes).",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 75, true
            c.clearing.kill_nearby, c.clearing.time_limit = true, 15
            for _, id in ipairs({ "breach", "ritual", "abyss", "delirium", "essence", "strongbox", "shrines", "exiles" }) do
                c.modules[id] = c.modules[id] or {}
                c.modules[id].enabled = true
            end
        end,
    },
}

Store.register("", {
    strategy = "AlchAndGo",
    hotkey = 0x75,
    clearing = {
        time_limit = 10, require_completed = true, explore_pct = 0, kill_bosses = true, kill_rares = true,
        kill_nearby = true, nearby_distance = 35, mob_limit = 0, max_deaths = 3, leave_when_full = true, wake_radius = 30,
    },
    evade = {
        enabled = true, white = false, magic = false, rare = false, unique = false, distance = 25,
        melee = true, on_death = true, volatile = true, projectiles = true, skills = true, ground = true,
        beams = true, predict = true, dodge = true, dodge_high_only = true, dodge_boss_only = false,
    },
    ignore = { timer = 10, threshold = 0, white = true, magic = true, rare = false, unique = false },
    priorities = {},
    breaks = { enabled = false, play_minutes = 120, break_minutes = 15, jitter = 20 },
    movement = { mouse_fallback = false, portal_key = 0x69, background = true },
    modules = {},
})

Bot.modules = {}
Bot.by_id = {}
Bot.errors = {}
Bot.running = false
Bot.status = "stopped"
Bot.phase = "idle"
Bot.stop_after_map = false
Bot.pilot = {
    casting = function() return false end,
    target_id = function() return nil end,
    reach = function() return 40 end,
}
Bot.map = nil
Bot.session = { started = nil, maps = 0, deaths = 0 }
Bot.events = {}

local logged = {}
local function log_once(key, text)
    if logged[key] ~= text then
        logged[key] = text
        core.log_warning(text)
    end
end

function Bot.event(text)
    table.insert(Bot.events, 1, { at = os.time(), text = text })
    while #Bot.events > 40 do table.remove(Bot.events) end
    core.log("Bot: " .. text)
end

for _, name in ipairs(Bot.MODULE_FILES) do
    local ok, m = pcall(require, "bot.modules." .. name)
    if ok and type(m) == "table" and m.id then
        Bot.modules[#Bot.modules + 1] = m
        Bot.by_id[m.id] = m
        Store.register("modules." .. m.id, m.defaults or {})
        for _, p in ipairs(m.priorities or {}) do
            Store.register("priorities", { [p.key] = p.default })
        end
    else
        Bot.errors[#Bot.errors + 1] = name .. ": " .. tostring(m)
        core.log_warning("Bot: module " .. name .. " failed to load: " .. tostring(m))
    end
end
Store.load()
do
    local c = Store.cfg()
    c.migrations = c.migrations or {}
    if not c.migrations.no_keep_away then
        c.migrations.no_keep_away = true
        if c.evade then
            c.evade.rare = false
            c.evade.unique = false
        end
        Store.touch()
    end
    if not c.migrations.boss_first then
        c.migrations.boss_first = true
        if c.clearing and c.clearing.explore_pct == 60 then c.clearing.explore_pct = 0 end
        Store.touch()
    end
    if not c.migrations.doors_first then
        c.migrations.doors_first = true
        if c.priorities and (c.priorities.doors == nil or c.priorities.doors == 1) then c.priorities.doors = 3 end
        Store.touch()
    end
    if not c.migrations.loot_filter_off then
        c.migrations.loot_filter_off = true
        if c.modules and c.modules.loot then c.modules.loot.apply_filter = false end
        Store.touch()
    end
end

Tasks.on_fail = function(task, note, given_up)
    Bot.event((given_up and "gave up on " or "failed: ") .. tostring(task.label) .. " (" .. tostring(note) .. ")")
    if tostring(note):find("no_way", 1, true) or tostring(note):find("no_path", 1, true) then
        if not Bot.door_search then Bot.event("no way to " .. tostring(task.label) .. ", looking for a door") end
        Bot.door_search = true
    end
end

local Stats = require("bot.stats")
Bot.stats = Stats

function Bot.cfg()
    return Store.cfg()
end

function Bot.mcfg(id)
    return Store.module(id)
end

function Bot.enabled(m)
    local mc = Store.module(m.id)
    if mc.enabled == nil then return m.default_on ~= false end
    return mc.enabled == true
end

function Bot.priority(key)
    local v = Store.cfg().priorities[key]
    if type(v) ~= "number" then return 1 end
    return v
end

function Bot.apply_strategy(name)
    for _, st in ipairs(Bot.STRATEGIES) do
        if st.name == name then
            local c = Store.cfg()
            c.strategy = name
            st.apply(c)
            Store.touch()
            return
        end
    end
end

local function area_kind(area)
    if not area then return "none" end
    if area:is_hideout() then return "hideout" end
    if area:is_town() then return "town" end
    return "map"
end

local function configure_evade()
    local e = Store.cfg().evade
    local d = e.distance or 25
    core.nav.set_evade_config({
        enabled = e.enabled,
        monsters = {
            white = { evade = e.white, distance = d, melee = e.melee },
            magic = { evade = e.magic, distance = d, melee = e.melee },
            rare = { evade = e.rare, distance = d, melee = e.melee },
            unique = { evade = e.unique, distance = d, melee = e.melee },
        },
        predict_movement = e.predict, on_death = e.on_death, volatile = e.volatile,
        ground_effects = e.ground, projectiles = e.projectiles, skills = e.skills, beams = e.beams,
    })
end
Bot.configure_evade = configure_evade

local ignore = { seen = {}, ignored = {} }

local function ignore_kind(rarity)
    local ig = Store.cfg().ignore
    if rarity == "unique" then return ig.unique end
    if rarity == "rare" then return ig.rare end
    if rarity == "magic" then return ig.magic end
    return ig.white
end

local function update_ignore(now)
    local id = Bot.pilot.target_id()
    if not id or ignore.ignored[id] then return end
    local e = core.object_manager.get_entity(id)
    if not e then return end
    local rarity = e:get_rarity()
    if not ignore_kind(rarity) then return end
    local v = e:get_vitals()
    local hp = v and v.life and v.life.max and v.life.max > 0 and (v.life.current / v.life.max) or nil
    local es = v and v.energy_shield and v.energy_shield.max and v.energy_shield.max > 0 and (v.energy_shield.current / v.energy_shield.max) or 0
    if not hp then return end
    local total = hp + es
    local s = ignore.seen[id]
    if not s then
        ignore.seen[id] = { at = now, total = total }
        return
    end
    local ig = Store.cfg().ignore
    if now - s.at >= ig.timer * 1000 then
        if (s.total - total) * 100 <= ig.threshold then
            ignore.ignored[id] = true
            Bot.event("ignoring " .. tostring(e:get_name() or "monster") .. ": no damage for " .. ig.timer .. " s")
        else
            ignore.seen[id] = { at = now, total = total }
        end
    end
end

function Bot.is_ignored(id)
    return ignore.ignored[id] == true
end

function Bot.combat_wanted()
    return Bot.running and Bot.phase == "map"
end

function Bot.filter(row)
    if not Bot.running or Bot.phase ~= "map" then return true end
    if row.id and ignore.ignored[row.id] then return false end
    local c = Store.cfg().clearing
    if row.boss == true then return c.kill_bosses ~= false end
    return true
end

local function make_ctx(now, me, area)
    local pos = me:get_position()
    return {
        now = now, me = me, pos = pos, area = area, bot = Bot, cfg = Store.cfg(),
        pilot = Bot.pilot, move = Move, act = Act, tasks = Tasks, map = Bot.map,
        enabled = Bot.enabled, priority = Bot.priority, mcfg = Bot.mcfg, log_once = log_once,
        event = Bot.event, score = Tasks.score,
    }
end

local function start_map(area, now)
    Bot.map = {
        id = area:get_id(), name = area:get_name() or area:get_id(), started = now, kills = 0,
        rare_kills = 0, loot = 0, value = 0, deaths = 0, exit_reason = nil, entered_at = os.time(),
    }
    Bot.event("entered " .. tostring(Bot.map.name))
end

local function finish_map(reason)
    if not Bot.map or Bot.map.finished then return end
    Bot.map.finished = true
    Bot.map.exit_reason = reason
    Stats.add_map(Bot.map)
    Bot.session.maps = Bot.session.maps + 1
end

local evading = { cell = nil, until_at = 0, logged = -math.huge }

local function evade(ctx)
    local e = ctx.cfg.evade
    if not e.enabled then return false end
    local d = core.nav.get_danger(ctx.pos)
    if not d or not d.in_danger then
        if evading.cell and ctx.now < evading.until_at and Move.dist(ctx.pos, evading.cell) > 3 then
            Bot.status = "evading"
            return true
        end
        evading.cell = nil
        return false
    end
    if ctx.now - evading.logged > 2000 then
        evading.logged = ctx.now
        local kinds = {}
        for _, src in ipairs(d.sources or {}) do kinds[#kinds + 1] = tostring(src.kind) end
        core.log("Bot: danger (" .. table.concat(kinds, ", ") .. (d.high and ", high" or "") .. ")")
    end
    local target = nil
    local tid = Bot.pilot.target_id()
    if tid then target = core.object_manager.get_entity(tid) end
    local safe = core.nav.find_safe_cell(ctx.pos, { target = target, max_distance = 30, reachable = true })
    if not safe or not safe.safe then return false end
    if e.dodge and (d.high or not e.dodge_high_only) then
        local dr = core.movement.get_dodge_roll()
        if dr and dr.ready and Act.every("dodge", 900, ctx.now) then
            Move.urgent(ctx, safe)
            evading.cell, evading.until_at = { x = safe.x, y = safe.y }, ctx.now + 800
            core.movement.set_dodge_roll_state(true)
            Bot.release_dodge = true
            Bot.status = "dodging"
            return true
        end
    end
    if not evading.cell or Move.dist(evading.cell, safe) > 4 then
        Move.urgent(ctx, safe)
        evading.cell, evading.until_at = { x = safe.x, y = safe.y }, ctx.now + 800
    end
    Bot.status = "evading"
    return true
end

local function goals(ctx)
    local clear = Bot.by_id.clear
    if not clear then return false, {} end
    return clear.complete(ctx)
end

local function want_exit(ctx)
    local c = ctx.cfg.clearing
    local m = Bot.map
    local elapsed = (ctx.now - m.started) / 1000
    if c.time_limit > 0 and elapsed > c.time_limit * 60 then return "time limit" end
    if m.deaths >= c.max_deaths then return "too many deaths" end
    if c.leave_when_full and core.inventory.find_space(1, 1, "main") == nil then return "inventory full" end
    local done = goals(ctx)
    if done then return "map done" end
    return nil
end

local CLEAR_BEFORE_PORTAL = 45

local function enemies_near(range)
    local n = 0
    for _, r in ipairs(core.combat.get_threats({ range = range, limit = 20 }) or {}) do
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not (r.id and ignore.ignored[r.id]) then n += 1 end
    end
    return n
end

local function ritual_running()
    local okS, s = pcall(core.league.ritual.get_state)
    return okS and type(s) == "table" and s.in_ritual == true
end

local function exit_map(ctx, reason)
    Bot.phase = "map"
    if reason ~= "too many deaths" and ritual_running() then
        Bot.status = "finishing the ritual before leaving"
        return
    end
    if reason ~= "too many deaths" and (Bot.pilot.target_id() or enemies_near(CLEAR_BEFORE_PORTAL) > 0) then
        Bot.status = "killing what is left before leaving (" .. reason .. ")"
        if not Bot.pilot.target_id() then
            local best = nil
            for _, r in ipairs(core.combat.get_threats({ range = CLEAR_BEFORE_PORTAL, limit = 20 }) or {}) do
                if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not (r.id and ignore.ignored[r.id]) then
                    if not best or r.distance < best.distance then best = r end
                end
            end
            if best then Move.to(ctx, { x = best.x, y = best.y }, "leftover:" .. tostring(best.id), { near = math.max(4, Bot.pilot.reach() * 0.5) }) end
        end
        return
    end
    finish_map(reason)
    local portal = Act.own_portal(ctx.me, 60)
    if portal then
        local st = Act.interact(ctx, portal, "exit_portal")
        Bot.status = "leaving: " .. reason .. " (" .. st .. ")"
        return
    end
    local left = core.map.get_portals_left()
    if left == 0 then
        Bot.status = "no portals left"
        return
    end
    Act.open_portal(ctx.now, ctx.cfg.movement.portal_key)
    Bot.status = "opening a portal (" .. reason .. ")"
end

local function map_tick(ctx)
    if not Bot.map or Bot.map_new then
        Bot.map_new = false
        start_map(ctx.area, ctx.now)
    end
    update_ignore(ctx.now)
    if evade(ctx) then return end
    local reason = want_exit(ctx)
    local loot_waiting = false
    local list = Tasks.collect(Bot.modules, ctx)
    for _, t in ipairs(list) do
        if (t.collect or t.module.id == "loot") and not Tasks.blacklist[t.key] and not Tasks.done[t.key] then loot_waiting = true end
    end
    local hostile = reason ~= nil and reason ~= "too many deaths" and (enemies_near(CLEAR_BEFORE_PORTAL) > 0 or ritual_running())
    if reason and not hostile and not (loot_waiting and reason == "map done") then
        exit_map(ctx, reason)
        return
    end
    local task = Tasks.choose(list)
    if not task then
        if reason then exit_map(ctx, reason) return end
        Bot.status = "nothing to do"
        local done = goals(ctx)
        if not done and Bot.by_id.clear and not Bot.map.dumped then
            Bot.map.dumped = true
            local ok, text = pcall(Bot.by_id.clear.debug, ctx)
            local path, why = core.storage.export_file("bot_nothing_to_do.txt", ok and text or tostring(text))
            core.log("Bot: nothing to do, state follows (" .. tostring(path or why) .. ")")
            for line in string.gmatch((ok and text or tostring(text)) .. "\n", "([^\n]*)\n") do core.log("Bot state: " .. line) end
        end
        if not done and ctx.now - Bot.map.started > 15000 then
            local m = Bot.map
            if (m.retries or 0) < 3 and (not m.retry_at or ctx.now - m.retry_at > 15000) then
                m.retries = (m.retries or 0) + 1
                m.retry_at = ctx.now
                Bot.door_search = true
                for key in pairs(Tasks.blacklist) do
                    if tostring(key):find("^explore:") or key == "boss_spot" then Tasks.blacklist[key] = nil end
                end
                Tasks.failed = {}
                Move.reset()
                Bot.event("no way on, looking for doors and retrying (" .. m.retries .. "/3)")
            end
            if m.retry_at and ctx.now - m.retry_at < 15000 then
                Bot.status = "looking for a way on (doors, stairs)"
                return
            end
            exit_map(ctx, "nothing left")
        end
        return
    end
    local st, note = Tasks.run(task, ctx)
    Bot.status = task.label .. (note and (": " .. note) or "") .. (st and (" [" .. st .. "]") or "")
end

local visit = { done = {}, area = nil }

local function town_tick(ctx)
    if visit.area ~= ctx.area:get_id() then
        visit = { done = {}, area = ctx.area:get_id(), arrived = ctx.now }
        Move.reset()
        if Bot.map and not Bot.map.finished then finish_map("left the map") end
        Bot.map = nil
        if Bot.stop_after_map then
            Bot.stop("scheduled stop")
            return
        end
        if Stats.break_due(ctx.cfg, ctx.now) then
            Bot.phase = "break"
        end
    end
    if Bot.phase == "break" then
        local left = Stats.break_left(ctx.now)
        if left > 0 then
            Bot.status = "on a break: " .. math.ceil(left / 60000) .. " min left"
            return
        end
        Stats.break_done(ctx.cfg, ctx.now)
        Bot.event("break over")
    end
    Bot.phase = "town"
    for _, m in ipairs(Bot.modules) do
        if m.scope == "town" and Bot.enabled(m) and not visit.done[m.id] then
            local need, why = true, nil
            if m.need then need, why = m.need(ctx) end
            if not need then
                visit.done[m.id] = true
            else
                local ok, st, note = pcall(m.run, ctx)
                if not ok then
                    log_once("town " .. m.id, "Bot: " .. m.id .. " error: " .. tostring(st))
                    visit.done[m.id] = true
                    Bot.event(m.name .. " failed: " .. tostring(st))
                elseif st == "done" or st == "fail" then
                    visit.done[m.id] = true
                    if st == "fail" then Bot.event(m.name .. ": " .. tostring(note)) end
                    if m.id == "device" and st == "fail" then Bot.stop(tostring(note)) end
                else
                    Bot.status = m.name .. (note and (": " .. note) or "")
                end
                return
            end
        end
    end
    Bot.status = "waiting in " .. ctx.area:get_name()
end

function Bot.start()
    if Bot.running then return end
    configure_evade()
    Bot.running = true
    Bot.stop_after_map = false
    Bot.phase = "idle"
    Bot.session = { started = core.get_update_time(), maps = 0, deaths = 0 }
    Stats.session_start(Store.cfg(), core.get_update_time())
    Tasks.reset()
    Move.reset()
    Act.reset()
    visit = { done = {}, area = nil }
    local area = core.object_manager.get_current_area()
    for _, m in ipairs(Bot.modules) do
        if m.on_area then pcall(m.on_area, area) end
    end
    Bot.event("started (" .. tostring(Store.cfg().strategy) .. ", profile " .. Store.profile_name() .. ")")
end

function Bot.stop(reason)
    if not Bot.running then return end
    Bot.running = false
    Bot.phase = "idle"
    Bot.status = "stopped: " .. tostring(reason)
    Move.release_all()
    Act.release_due(math.huge)
    Move.reset()
    Bot.event("stopped: " .. tostring(reason))
end

function Bot.toggle()
    if Bot.running then Bot.stop("hotkey") else Bot.start() end
end

local key_prev = false

function Bot.poll_hotkey(focused)
    local vk = Store.cfg().hotkey or 0
    local down = focused and vk ~= 0 and core.input.is_key_down(vk)
    if down and not key_prev then Bot.toggle() end
    key_prev = down
end

local status_log = { text = nil, at = -math.huge }

local function log_status(now)
    if Bot.running and Bot.status ~= status_log.text and now - status_log.at > 1000 then
        status_log.text, status_log.at = Bot.status, now
        core.log("Bot status: " .. tostring(Bot.status) .. " | move: " .. tostring(Move.status))
    end
end

function Bot.tick(now)
    log_status(now)
    Store.flush()
    Move.mouse_fallback = Store.cfg().movement.mouse_fallback == true
    Move.avoid_danger = Store.cfg().evade.enabled == true
    Move.poll_tracked()
    Act.release_due(now)
    if Bot.release_dodge then
        Bot.release_dodge = false
        core.movement.set_dodge_roll_state(false)
    end
    if not Bot.running then return end
    local input = core.input.get_state()
    if not input.game_focused and not Store.cfg().movement.background then
        Bot.status = "paused: game not in focus"
        return
    end
    if input.paused then
        Bot.status = "paused: panic key"
        return
    end
    local area = core.object_manager.get_current_area()
    local me = core.object_manager.get_local_player()
    if not area or not me or not me:is_valid() then return end
    if core.get_stage() ~= core.stage.IN_GAME then
        Bot.status = "loading"
        return
    end
    if not me:is_alive() then
        Bot.status = "dead"
        if Act.every("resurrect", 2000, now) then core.game_ui.resurrect("checkpoint") end
        return
    end
    local ctx = make_ctx(now, me, area)
    if not ctx.pos then return end
    local kind = area_kind(area)
    if kind == "map" then
        Bot.phase = "map"
        map_tick(ctx)
    else
        town_tick(ctx)
    end
end

function Bot.area_change(area)
    Bot.map_new = true
    Bot.door_search = false
    visit = { done = {}, area = nil }
    Tasks.reset()
    Move.reset()
    ignore = { seen = {}, ignored = {} }
    for _, m in ipairs(Bot.modules) do
        if m.on_area then pcall(m.on_area, area) end
    end
end

function Bot.on_death()
    if not Bot.running then return end
    Bot.session.deaths = Bot.session.deaths + 1
    if Bot.map then Bot.map.deaths = Bot.map.deaths + 1 end
    Stats.add_death()
    Bot.event("died")
end

function Bot.on_entity_died(e)
    if not Bot.running or not Bot.map or not e then return end
    if e:is_hostile() == false then return end
    Bot.map.kills = Bot.map.kills + 1
    local r = e:get_rarity()
    if r == "rare" or r == "unique" then Bot.map.rare_kills = Bot.map.rare_kills + 1 end
    for _, m in ipairs(Bot.modules) do
        if m.on_entity_died then pcall(m.on_entity_died, e) end
    end
end

function Bot.on_teleport(at)
    Move.reset()
    for _, m in ipairs(Bot.modules) do
        if m.on_teleport then pcall(m.on_teleport, at) end
    end
end

function Bot.on_entity_added(e)
    for _, m in ipairs(Bot.modules) do
        if m.on_entity_added then pcall(m.on_entity_added, e) end
    end
end

function Bot.note_loot(value)
    if Bot.map then
        Bot.map.loot = Bot.map.loot + 1
        Bot.map.value = Bot.map.value + (value or 0)
    end
end

return Bot
