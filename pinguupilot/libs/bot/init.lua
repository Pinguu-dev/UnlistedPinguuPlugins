local Trace = require("bot.trace")
local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local Act = require("bot.act")
local Objectives = require("bot.objectives")
local Dangers = require("bot.evade.dangers")
local okP, Patterns = pcall(require, "bot.evade.runner")
if not okP then
    core.log_warning("Bot: evade patterns unavailable: " .. tostring(Patterns))
    Patterns = nil
end

local Bot = {}

Bot.MODULE_FILES = {
    "story", "clear", "loot", "chests", "breakables", "shrines", "strongbox", "essence", "breach", "ritual", "expedition", "abyss", "delirium",
    "exiles", "monoliths", "remnants", "doors", "transitions", "checkpoints", "waypoints", "wildwood", "vaal", "revive", "specials", "playerhideout",
    "questitems", "hideout", "vendor", "guildrestock", "stash", "reforge", "exchange", "merchant", "well", "omens", "vaaltemple", "device",
}

Bot.STRATEGIES = {
    {
        name = "AlchAndGo",
        text = "Goes for the map boss, fights what is close to the way and leaves. Explores only to find the boss. Fast maps.",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 0, true
            c.clearing.kill_nearby, c.clearing.time_limit = true, 10
            c.clearing.objectives_only = false
        end,
    },
    {
        name = "FullClear",
        text = "Explores almost the whole map and kills everything on the way. Slower, more loot.",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 90, true
            c.clearing.kill_nearby, c.clearing.nearby_distance, c.clearing.time_limit = true, 60, 20
            c.clearing.objectives_only = false
        end,
    },
    {
        name = "BossRusher",
        text = "Does nothing but the map objectives and leaves: the boss, plus Breach, Ritual, Shrines and so on only when the map asks for them.",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 0, false
            c.clearing.kill_nearby, c.clearing.nearby_distance, c.clearing.time_limit = false, 15, 8
            c.clearing.objectives_only = true
        end,
    },
    {
        name = "ContentFarmer",
        text = "Runs every league mechanic it finds (Breach, Ritual, Abyss, Delirium, Essences, Strongboxes).",
        apply = function(c)
            c.clearing.require_completed, c.clearing.explore_pct, c.clearing.kill_rares = true, 75, true
            c.clearing.kill_nearby, c.clearing.time_limit = true, 15
            c.clearing.objectives_only = false
            for _, id in ipairs({ "breach", "ritual", "abyss", "delirium", "essence", "strongbox", "shrines", "exiles" }) do
                c.modules[id] = c.modules[id] or {}
                c.modules[id].enabled = true
            end
        end,
    },
}

table.insert(Bot.STRATEGIES, {
    name = "Story",
    text = "Plays the campaign with a new character. Acts 1 to 4 so far.",
    apply = function(c)
        c.clearing.kill_rares, c.clearing.kill_nearby, c.clearing.nearby_distance = true, true, 35
        c.clearing.objectives_only, c.clearing.explore_pct, c.clearing.time_limit = false, 0, 0
    end,
})

local STORY_ALWAYS = { story = true, clear = true, doors = true, transitions = true, waypoints = true }
local STORY_OPTIONAL = { loot = true, chests = true, breakables = true, shrines = true, checkpoints = true }
local STORY_TOWN = { vendor = true, stash = true, well = true, questitems = true }
local STORY_TOWN_MS = 60000
local PLAYER_PANELS = { "inventory", "passive_tree", "character", "skill_panel", "skill_gem_craft", "support_gem_craft", "spirit_gem_craft" }
local PLAYER_PANEL_MS = 600000

function Bot.story_on()
    return Store.cfg().strategy == "Story"
end

function Bot.fight_distance()
    local from = Bot.story_on() and Store.module("story") or Store.cfg().clearing
    return tonumber(from.fight_distance) or 0
end

Store.register("", {
    strategy = "AlchAndGo",
    hotkey = 0x75,
    clearing = {
        time_limit = 10, require_completed = true, explore_pct = 0, kill_bosses = true, kill_rares = true,
        kill_nearby = true, nearby_distance = 35, mob_limit = 0, max_deaths = 3, leave_when_full = true, town_when_full = true, wake_radius = 30,
        fight_distance = 10, circle = true, objectives_only = false,
    },
    overlay = { enabled = true, style = "full", way = true },
    evade = {
        enabled = true, white = false, magic = false, rare = false, unique = false, distance = 25,
        melee = true, on_death = true, volatile = true, projectiles = true, skills = true, ground = true,
        beams = true, predict = true, dodge = true, dodge_high_only = true, dodge_boss_only = false,
        attacks = true, delayed = true, react = 1, attack_white = false, attack_magic = false, attack_rare = true, attack_unique = true,
        boss_patterns = true, effect_patterns = true, sanctum_patterns = true, ultimatum_patterns = true,
        void_fog = true, void_fog_high = false, void_fog_radius = 50,
        strike = true, strike_every = 2, dodge_low_near_boss = false, stay_in_range = false, ignore_fog_targets = true, roll_travel = false,
        sprint_travel = false, sprint_range = 80, roll_stuck = true, roll_stuck_after = 5, interaction_clear_radius = 45, rush_interactions = true,
    },
    ignore = { timer = 10, threshold = 0, white = true, magic = true, rare = false, unique = false },
    priorities = {},
    breaks = { enabled = false, play_minutes = 120, break_minutes = 15, jitter = 20 },
    movement = { mouse_fallback = false, portal_key = 0x69, background = true, auto_login = true, continuous = false },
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
    interrupt_channel = function() return false end,
    target_id = function() return nil end,
    out_of_reach = function() return false end,
    reach = function() return 40 end,
}
Bot.map = nil
Bot.session = { started = nil, maps = 0, deaths = 0, loot = 0, value = 0, value_ex = 0 }
Bot.events = {}
Bot.pickups = {}

local PICKUPS = 6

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

function Bot.migrate(c)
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
    if not c.migrations.objectives_only then
        c.migrations.objectives_only = true
        if c.strategy == "BossRusher" and c.clearing then
            c.clearing.objectives_only, c.clearing.kill_nearby = true, false
        end
        Store.touch()
    end
    if not c.migrations.doors_first then
        c.migrations.doors_first = true
        if c.priorities and (c.priorities.doors == nil or c.priorities.doors == 1) then c.priorities.doors = 3 end
        Store.touch()
    end
    if not c.migrations.loot_radius_all then
        c.migrations.loot_radius_all = true
        if c.modules and c.modules.loot then c.modules.loot.radius = 0 end
        Store.touch()
    end
    if not c.migrations.value_in_ex then
        c.migrations.value_in_ex = true
        local vm = c.modules and c.modules.vendor
        for _, rule in ipairs(vm and vm.ignore or {}) do
            for _, cond in ipairs(rule.conds or {}) do
                if cond.field == "value" and tonumber(cond.value) == 0.2 then cond.value = 60 end
            end
        end
        Store.touch()
    end
    if not c.migrations.loot_filter_off then
        c.migrations.loot_filter_off = true
        if c.modules and c.modules.loot then c.modules.loot.apply_filter = false end
        Store.touch()
    end
end

for _, name in ipairs(Store.profile_names()) do Bot.migrate(Store.profile(name)) end
do
    local c=Store.cfg()
    if not c.migrations.waystone_exchange_enabled then
        c.migrations.waystone_exchange_enabled=true
        local e=Store.module("exchange")
        e.enabled=true
        e.map_crafting_restock=true
        Store.touch()
    end
    if not c.migrations.temple_architect_moving_enabled then
        c.migrations.temple_architect_moving_enabled=true
        Store.module("vaaltemple").architect_moving=true
        Store.touch()
        Store.flush()
    end
end

local STORY_RETRY_MS = 3000

Tasks.on_fail = function(task, note, given_up)
    Bot.event((given_up and "gave up on " or "failed: ") .. tostring(task.label) .. " (" .. tostring(note) .. ")")
    if tostring(note):find("no_way", 1, true) or tostring(note):find("no_path", 1, true) then
        if not Bot.door_search then Bot.event("no way to " .. tostring(task.label) .. ", looking for a door") end
        Bot.door_search = true
    end
end

Bot.by_id.story.attach(Bot)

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

function Bot.allows(m)
    if Bot.story_on() then
        if m.id == "ritual" then return Bot.by_id.story.allows_ritual() end
        return STORY_ALWAYS[m.id] == true or STORY_OPTIONAL[m.id] == true and Bot.enabled(m)
    end
    return m.id ~= "story" and Objectives.allows(Bot.map, m.id, Bot.enabled(m))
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
    if area:get_id() == require("bot.atlas").MONASTERY then return "hub" end
    if area:is_hideout() then return "hideout" end
    if area:is_town() then return "town" end
    return "map"
end

local function configure_evade()
    local e = Store.cfg().evade
    local d = e.distance or 25
    local function per(r)
        local melee = e["melee_" .. r]
        if melee == nil then melee = e.melee end
        if Dangers.live then melee = false end
        return { evade = e[r], distance = tonumber(e["distance_" .. r]) or d, melee = melee }
    end
    core.nav.set_evade_config({
        enabled = e.enabled,
        monsters = { white = per("white"), magic = per("magic"), rare = per("rare"), unique = per("unique") },
        predict_movement = e.predict, on_death = e.on_death, volatile = e.volatile,
        ground_effects = e.ground, projectiles = e.projectiles and not Dangers.live, skills = e.skills, beams = e.beams,
    })
end
Bot.configure_evade = configure_evade
Bot.dangers = Dangers
Dangers.on_change = configure_evade

local Immune = require("bot.immune")
local ignore = { seen = {}, ignored = {} }
local IGNORE_GAP_MS = 1000
local IGNORE_NEAR = 40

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
    if not require("snapshot").attackable(e) then ignore.seen[id] = nil; return end
    local rarity = e:get_rarity()
    if not ignore_kind(rarity) then return end
    local v = e:get_vitals()
    local hp = v and v.life and v.life.max and v.life.max > 0 and (v.life.current / v.life.max) or nil
    local es = v and v.energy_shield and v.energy_shield.max and v.energy_shield.max > 0 and (v.energy_shield.current / v.energy_shield.max) or 0
    if not hp then return end
    local kind = (rarity == "normal" or rarity == "magic") and Immune.kind(e) or nil
    if hp > 0 and hp < 0.999 then Immune.was_hurt(kind) end
    local total = hp + es
    local s = ignore.seen[id]
    local okD, d = pcall(e.distance, e)
    local near = not (okD and tonumber(d)) or d <= IGNORE_NEAR
    if not s or not near or now - s.last > IGNORE_GAP_MS then
        ignore.seen[id] = { at = now, last = now, total = total }
        return
    end
    s.last = now
    local ig = Store.cfg().ignore
    local wait = Immune.wait(kind, ig.timer)
    if Bot.pilot.sand_active and Bot.pilot.sand_active() then
        if Bot.pilot.sand_marked and Bot.pilot.sand_marked(id) then wait=math.max(wait,8)
        elseif Bot.pilot.sand_primed and not Bot.pilot.sand_primed() then wait=math.max(wait,5) end
    end
    if now - s.at >= wait * 1000 then
        if (s.total - total) * 100 <= ig.threshold then
            ignore.ignored[id] = true
            if s.total <= total then Immune.unhurt(kind) end
            Bot.event("ignoring " .. tostring(e:get_name() or "monster") .. ": no damage for " .. wait .. " s")
        else
            ignore.seen[id] = { at = now, last = now, total = total }
        end
    end
end

function Bot.ignore(id)
    if id then ignore.ignored[id] = true end
end

function Bot.is_ignored(id)
    return ignore.ignored[id] == true or Immune.has(id)
end

local engage = { pos = nil, still_at = nil, tid = nil, hp = nil, hp_at = nil }

function Bot.engage_watch(ctx)
    local tid = Bot.pilot.target_id()
    if not tid then
        engage.tid = nil
        return false
    end
    local e = core.object_manager.get_entity(tid)
    if not require("snapshot").attackable(e) or Bot.encounter_blocked({ id = tid, entity = e }) then
        engage.tid = nil
        return false
    end
    local p = e and e:get_position()
    if not p then return false end
    if not engage.pos or Move.dist(engage.pos, ctx.pos) > 3 then
        engage.pos, engage.still_at = { x = ctx.pos.x, y = ctx.pos.y }, ctx.now
    end
    local okH, hp = pcall(e.get_health, e)
    hp = okH and tonumber(hp) or nil
    if engage.tid ~= tid or (hp and engage.hp and hp < engage.hp) or not engage.hp_at then
        engage.tid, engage.hp, engage.hp_at = tid, hp, ctx.now
    end
    local d = Move.dist(ctx.pos, p)
    if d > 6 and ctx.now - engage.still_at > 2000 and ctx.now - engage.hp_at > 3000 then
        Bot.status = "target takes no damage, walking up to it"
        local res = Move.to(ctx, p, "engage:" .. tostring(tid), { near = 4, urgent = true })
        if res == "fail" then
            engage.hp_at = ctx.now
            return false
        end
        return true
    end
    return false
end

local Circle = require("bot.circle")
local NO_DAMAGE_MS = 3000

function Move.circle(ctx, target, near)
    if Store.cfg().clearing.circle == false then return false end
    if Bot.pilot.sand_active and Bot.pilot.sand_active() and Bot.pilot.sand_primed and not Bot.pilot.sand_primed() then return false end
    if engage.tid ~= nil and engage.tid == Bot.pilot.target_id() and engage.hp_at and ctx.now - engage.hp_at > NO_DAMAGE_MS then return false end
    return Circle.step(ctx, target, near)
end

local survive = { cornered = -math.huge, hp = nil, hit_at = -math.huge, pos = nil, still_at = 0, tid = nil, thp = nil, dealt_at = 0, dest = nil, dest_at = -math.huge, issued_at = -math.huge }

survive.vitals = require("bot.vitals")
survive.MANA_HIT = 0.12

function survive.record(ctx, v)
    local h = survive.hist or {}
    survive.hist = h
    local last = h[#h]
    local mana = v.part > 0 and v.mana or nil
    if last and ((last.life == v.life and last.es == v.es and last.mana == mana) or ctx.now - last.at < 200) then return end
    local row = { at = ctx.now, life = v.life, es = v.es, mana = mana, left = v.left, x = ctx.pos.x, y = ctx.pos.y, status = tostring(Bot.status) }
    if last and v.left < last.left - math.min(80, v.full * 0.08) then
        local near = {}
        for _, e in ipairs(core.object_manager.get_entities({ max_distance = 35 }) or {}) do
            local okK, kind = pcall(e.get_kind, e)
            if okK and kind ~= "item" and kind ~= "player" then
                local ok, path = pcall(e.get_path, e)
                local name = ok and tostring(path):match("([^/]+)$") or "?"
                near[name] = (near[name] or 0) + 1
            end
        end
        local parts = {}
        for name, n in pairs(near) do parts[#parts + 1] = name .. " x" .. n end
        local okG, effects = pcall(core.combat.get_ground_effects, { max_distance = 5, harmful_only = true })
        for _, g in ipairs(okG and type(effects) == "table" and effects or {}) do
            if g.contains_player then parts[#parts + 1] = "standing in " .. tostring(g.kind) .. "/" .. tostring(g.buff_definition) end
        end
        local okD, danger = pcall(core.nav.get_danger_areas, { center = { x = ctx.pos.x, y = ctx.pos.y }, radius = 30 })
        for _, a in ipairs(okD and type(danger) == "table" and danger.areas or {}) do parts[#parts + 1] = "danger " .. tostring(a.kind) .. " " .. tostring(a.id) end
        for _, b in ipairs(ctx.me:get_buffs() or {}) do
            local name = tostring(b.name)
            if not name:find("reservation", 1, true) then parts[#parts + 1] = "buff " .. name end
        end
        row.info = table.concat(parts, ", ")
    end
    h[#h + 1] = row
    if #h > 40 then table.remove(h, 1) end
end

function survive.report()
    local h = survive.hist or {}
    local now = core.get_update_time()
    for _, row in ipairs(h) do
        if now - row.at <= 6000 then
            core.log(string.format("Bot: death log -%.2f s life %d shield %d%s at %d,%d %s%s", (now - row.at) / 1000, row.life, row.es, row.mana and " mana " .. math.floor(row.mana) or "",
                row.x, row.y, row.status, row.info and " | " .. row.info or ""))
        end
    end
    survive.hist = nil
end
Bot.report_damage = survive.report

local RETREAT_CELLS = 28
local RETREAT_WAYS = 12
local PUSH_STUCK_MS = 250
local PUSH_HOLD_MS = 250
local FLEE_HOLD_MS = 3000
local CORNER_CELLS = 6
local CORNER_MS = 1200
local CORNER_FIGHT_MS = 3000

local function crowd(rows, x, y)
    local n = 0
    for _, r in ipairs(rows) do
        local d = math.sqrt((r.x - x) ^ 2 + (r.y - y) ^ 2)
        if d < RETREAT_CELLS then n += 1 - d / RETREAT_CELLS end
    end
    return n
end

local function retreat_cell(ctx)
    local rows = {}
    for _, r in ipairs(require("snapshot").threats({ range = 45, limit = 40 }) or {}) do
        if r.x and r.y and require("snapshot").attackable_row(r) and not Bot.encounter_blocked(r) then rows[#rows + 1] = r end
    end
    if #rows == 0 then return nil end
    local ways = {}
    for i = 1, RETREAT_WAYS do
        local a = i * 2 * math.pi / RETREAT_WAYS
        local x, y = ctx.pos.x + math.cos(a) * RETREAT_CELLS, ctx.pos.y + math.sin(a) * RETREAT_CELLS
        ways[i] = { x = x, y = y, n = crowd(rows, x, y) }
    end
    table.sort(ways, function(p, q) return p.n < q.n end)
    for _, w in ipairs(ways) do
        local okW, cell = pcall(core.nav.find_walkable_cell, w.x, w.y, 8, { reachable = true })
        if okW and type(cell) == "table" and Move.dist(ctx.pos, cell) > 12 and not Move.fenced(cell) then
            local okD,d=pcall(require("bot.crystals").danger,cell)
            if okD and d and not d.in_danger then return { x = cell.x, y = cell.y } end
        end
    end
    return nil
end

function survive.corner(ctx)
    local a, now = survive.anchor, ctx.now
    if not a or Move.dist(a, ctx.pos) > CORNER_CELLS then
        a = { x = ctx.pos.x, y = ctx.pos.y, at = now }
        survive.anchor = a
    end
    if now < survive.cornered or now - a.at < CORNER_MS or now - survive.hit_at > CORNER_MS or now - survive.dealt_at < CORNER_MS then return end
    survive.cornered = now + CORNER_FIGHT_MS
    survive.dest, survive.flee_cell, survive.pushed = nil, nil, nil
    core.log("Bot: cornered, no way out, fighting back")
end

function survive.is_cornered(now)
    return now < survive.cornered
end

function survive.push(ctx, cell, hold)
    if hold then Bot.dodge_until = ctx.now + PUSH_HOLD_MS end
    local p = survive.pushed
    if not p or ctx.now - p.seen > 500 or Move.dist(p, ctx.pos) > 2 then
        survive.pushed = { x = ctx.pos.x, y = ctx.pos.y, at = ctx.now, seen = ctx.now }
        return
    end
    p.seen = ctx.now
    if ctx.now - p.at > PUSH_STUCK_MS and Move.roll(ctx, cell, nil, true) then
        p.at = ctx.now
        core.log("Bot: surrounded, rolling out")
    end
end

function Bot.hit_at()
    return survive.hit_at
end

function survive.flee(ctx, v)
    -- CI builds have one life but their energy shield is the survival pool.
    local ci = v.life_max <= 1 and v.es_max > 0
    if v.life_max <= 1 and not ci then return false end
    local draining = ci and (v.share < 0.4 or (survive.fleeing and v.share < 0.65))
    for _, name in ipairs({ "poison", "bleeding" }) do
        local ok, has = pcall(ctx.me.has_buff, ctx.me, name)
        if ok and has == true then draining = true end
    end
    -- Begin the Sands build's ailment recovery before the life pool collapses.
    local sand=Bot.pilot.sand_active and Bot.pilot.sand_active()
    local limit = sand and (survive.fleeing and 0.75 or 0.60) or (survive.fleeing and 0.6 or 0.4)
    local opener=Bot.pilot.sand_unbuffed and Bot.pilot.sand_unbuffed()
    local opener_low=opener and (v.share<(survive.fleeing and 0.56 or 0.38) or v.body<0.48)
    if not opener_low and (not draining or (ci and v.share >= (survive.fleeing and 0.65 or 0.4)) or (not ci and v.body >= limit)) then
        if survive.fleeing then core.log(string.format("Bot: poison or bleeding is over, going on (life %d%%)", math.floor(v.body * 100))) end
        survive.fleeing, survive.flee_cell, survive.flee_from = nil, nil, nil
        return false
    end
    local near = false
    for _, t in ipairs(require("snapshot").threats({ range = 60, limit = 30 }) or {}) do
        if t.targetable ~= false and (t.health_percent == nil or t.health_percent > 0) and not Bot.encounter_blocked(t) then near = true end
    end
    if not near then return false end
    if not survive.fleeing then
        survive.fleeing = true
        if opener_low then core.log(string.format("Bot: Glory opener defenses at %d%%; retreating before stun lock",math.floor(v.share*100)))
        else core.log(string.format("Bot: poison or bleeding at %d%% life, getting away from the enemies", math.floor(v.body * 100))) end
        survive.report()
    end
    if not survive.flee_cell or Move.dist(ctx.pos, survive.flee_cell) < 6 then
        survive.flee_cell, survive.flee_at = retreat_cell(ctx), nil
    end
    if not survive.flee_cell then return false end
    if not survive.flee_at or ctx.now - survive.flee_at > 300 then
        Move.issue(survive.flee_cell)
        survive.flee_at = ctx.now
    end
    survive.flee_from = survive.flee_from or ctx.now
    survive.push(ctx, survive.flee_cell, ctx.now - survive.flee_from < FLEE_HOLD_MS)
    survive.dest, survive.still_at = nil, ctx.now
    Bot.status = opener_low and "Glory opener: recovering defenses" or (ci and "low energy shield, retreating" or "poisoned or bleeding, getting away")
    return true
end

function survive.side_cell(ctx, target)
    local base = math.atan2(ctx.pos.y - target.y, ctx.pos.x - target.x)
    local radius = math.max(14, math.min(30, Move.dist(ctx.pos, target)))
    local fallback = nil
    survive.side = -(survive.side or -1)
    for _, turn in ipairs({ 1.0, 1.4, -1.0, -1.4, 1.8, -1.8 }) do
        local a = base + turn * survive.side
        local ok, c = pcall(core.nav.find_walkable_cell, math.floor(target.x + math.cos(a) * radius), math.floor(target.y + math.sin(a) * radius), 6, { reachable = true })
        if ok and type(c) == "table" and Move.dist(ctx.pos, c) > 8 then
            local cell = { x = c.x, y = c.y }
            local okD, danger = pcall(core.nav.get_danger, cell)
            local risky = okD and type(danger) == "table" and danger.in_danger == true
            if not risky then return cell end
            fallback = fallback or cell
        end
    end
    return fallback
end

Bot.survive = survive

survive.strike = {}
survive.STRIKE_MS = 1200
survive.STRIKE_GAP_S = 0.6
survive.STRIKE_WAIT_MS = 1500
survive.STRIKE_RETRY_MS = 500
survive.STRIKE_RESET_MS = 1500
survive.STRIKE_MIN_SHARE = 0.35

function Bot.striking()
    local at = survive.strike.open
    return at ~= nil and core.get_update_time() < at + survive.STRIKE_MS
end

function survive.acting(me)
    local ok, a = pcall(me.get_action_state, me)
    return ok and type(a) == "table" and a.busy == true and a.moving ~= true and not tostring(a.action):lower():find("move", 1, true)
end

function survive.strike_now(ctx, near)
    local s, now, e = survive.strike, ctx.now, ctx.cfg.evade
    if e.strike == false then
        s.open, s.since = nil, nil
        return false
    end
    local casting = Bot.pilot.casting()
    if Bot.dodge_until and now < Bot.dodge_until then
        s.blocked_at, s.since = now, s.since or now
    elseif not s.open and now - (s.blocked_at or -math.huge) > survive.STRIKE_RESET_MS then
        s.since = nil
    end
    if casting and s.since then s.since = now end
    local must = Bot.dodge_must and now < Bot.dodge_must or (survive.now ~= nil and (survive.now.share < survive.STRIKE_MIN_SHARE or (Bot.pilot.sand_low_shield and Bot.pilot.sand_low_shield(survive.now))) and not survive.is_cornered(now))
    if s.open then
        s.cast = s.cast or casting
        local done = s.cast and not casting and not survive.acting(ctx.me)
        if not must and not done and now - s.open < survive.STRIKE_MS then
            Bot.status = "attacking between dodges"
            return true
        end
        if not s.cast then s.retry_at = now + survive.STRIKE_RETRY_MS end
        s.open, s.cast = nil, nil
        return false
    end
    if not s.since or must or now < (s.retry_at or 0) then return false end
    local waited = now - s.since - (tonumber(e.strike_every) or 2) * 1000
    if waited < 0 then return false end
    local due = Dangers.due
    if due and due.t and due.t < survive.STRIKE_GAP_S and waited < survive.STRIKE_WAIT_MS then return false end
    if near(Bot.pilot.reach()) == 0 then return false end
    s.open, s.cast = now, nil
    Move.stop_moving()
    core.log(string.format("Bot: %.1f s without an attack, attacking between dodges", (now - s.since) / 1000))
    Bot.status = "attacking between dodges"
    return true
end

survive.JAM_MS = 500
survive.JAM_ROLL_MS = 300
survive.JAM_CELLS = 2
survive.JAM_GAP_MS = 400
survive.JAM_NEAR = 12
survive.JAM_LOSS = 0.08

function survive.jam(ctx, near)
    local now, v, j = ctx.now, survive.now, survive.jammed
    if not v then return false end
    if Bot.pilot.sand_unbuffed and Bot.pilot.sand_unbuffed() and Bot.pilot.sand_defensive_ready and Bot.pilot.sand_defensive_ready() and not (Bot.dodge_must and now<Bot.dodge_must) then return false end
    if not j or now - j.seen > survive.JAM_GAP_MS or Move.dist(j, ctx.pos) > survive.JAM_CELLS then
        survive.jammed = { x = ctx.pos.x, y = ctx.pos.y, at = now, seen = now, left = v.left }
        return false
    end
    j.seen = now
    if now - j.at < survive.JAM_MS or j.left - v.left < v.full * survive.JAM_LOSS then return false end
    if Bot.dodge_must and now < Bot.dodge_must or Bot.status == "waiting for the attack to end" or near(survive.JAM_NEAR) == 0 then return false end
    if not j.rolled then
        j.rolled = true
        local dr = core.movement.get_dodge_roll()
        local cell = dr and dr.ready and retreat_cell(ctx)
        if cell then Bot.pilot.interrupt_channel("surrounded dodge") end
        if cell and Move.roll(ctx, cell, survive.JAM_ROLL_MS, true) then
            j.at = now - survive.JAM_MS + survive.JAM_ROLL_MS
            Bot.status = "surrounded, rolling out"
            core.log("Bot: surrounded while dodging, rolling out")
            return true
        end
    end
    if ctx.cfg.evade.strike == false then return false end
    local s = survive.strike
    survive.jammed = nil
    survive.cornered = math.max(survive.cornered, now + survive.STRIKE_MS)
    s.open, s.cast = now, nil
    Move.stop_moving()
    Bot.status = "attacking between dodges"
    core.log("Bot: surrounded while dodging, attacking to get free")
    return true
end

function survive.sense(ctx)
    local v = survive.vitals.read(ctx.me)
    survive.now = v
    if not v then
        survive.hp, survive.mana = nil, nil
        return
    end
    survive.record(ctx, v)
    local hp = v.life + v.es
    if survive.hp and hp < survive.hp - 1 or v.part > 0 and survive.mana and v.mana < survive.mana - v.mana_max * survive.MANA_HIT then survive.hit_at = ctx.now end
    survive.hp, survive.mana = hp, v.mana
end

function Bot.survive_watch(ctx)
    local now = ctx.now
    local v = survive.now
    local hp = v and v.left
    survive.corner(ctx)
    local cornered = survive.is_cornered(now)
    if v and not cornered and survive.flee(ctx, v) then return true end
    if not survive.pos or Move.dist(survive.pos, ctx.pos) > 3 then
        survive.pos, survive.still_at, survive.still_hp = { x = ctx.pos.x, y = ctx.pos.y }, now, hp
    end
    if hp and (not survive.still_hp or hp > survive.still_hp) then survive.still_hp = hp end
    local tid = Bot.pilot.target_id()
    local te = tid and core.object_manager.get_entity(tid)
    local tp = te and te:get_position()
    local okH, thp = false, nil
    if te then okH, thp = pcall(te.get_health, te) end
    thp = okH and tonumber(thp) or nil
    if survive.tid ~= tid then
        survive.tid, survive.thp = tid, thp
    elseif thp and survive.thp and thp < survive.thp then
        survive.dealt_at, survive.thp = now, thp
    end
    if cornered then return false end
    -- Do not cancel an actual startup cast just because it has not yet
    -- produced damage. Explicit danger/ailment checks above still win.
    if Bot.pilot.sand_active and Bot.pilot.sand_active() and Bot.pilot.sand_primed and not Bot.pilot.sand_primed()
        and v and v.body>=0.65 and Bot.pilot.casting() then
        survive.dest, survive.still_at, survive.still_hp=nil,now,hp
        return false
    end
    if survive.dest and now - survive.dest_at < 2500 and Move.dist(ctx.pos, survive.dest) > 5 then
        if now - survive.issued_at > 300 then
            Move.issue(survive.dest)
            survive.issued_at = now
        end
        survive.push(ctx, survive.dest, true)
        Bot.status = "taking damage without hitting back, getting out"
        return true
    end
    survive.dest = nil
    if hp and tp and now - survive.hit_at < 400 and now - survive.still_at > 500 and survive.still_hp - hp > survive.still_hp * (v.part > 0 and 0.25 or 0.12) then
        local cell = survive.side_cell(ctx, tp)
        if cell then
            survive.dest, survive.dest_at, survive.issued_at = cell, now, now
            survive.still_at, survive.still_hp = now, hp
            Move.issue(cell)
            Bot.status = "losing life while standing, stepping aside"
            core.log("Bot: losing life while standing, stepping around the target")
            return true
        end
    end
    if now - survive.hit_at > 800 or now - survive.still_at < 1200 or now - survive.dealt_at < 1500 then return false end
    if tp and Move.dist(ctx.pos, tp) > 6 and now - survive.dealt_at > 1500 then
        if now - survive.issued_at > 300 then
            Move.issue(tp)
            survive.issued_at = now
        end
        survive.still_at = now
        Bot.status = "taking damage while standing, walking into the target"
        core.log("Bot: taking damage while standing still, walking straight to the target")
        return true
    end
    local cell = retreat_cell(ctx)
    if cell then
        survive.dest, survive.dest_at, survive.issued_at = cell, now, now
        survive.still_at = now
        Move.issue(cell)
        Bot.status = "taking damage without hitting back, getting out"
        core.log("Bot: taking damage without hitting back, moving away from the pack")
        return true
    end
    return false
end

function Bot.combat_wanted()
    if Bot.hold_combat_until and core.get_update_time() < Bot.hold_combat_until then return false end
    local now = core.get_update_time()
    if Bot.dodge_must and now < Bot.dodge_must then return false end
    if Bot.striking() then return Bot.running and Bot.phase == "map" end
    if Bot.dodge_until and now < Bot.dodge_until and not survive.is_cornered(now) then return false end
    return Bot.running and Bot.phase == "map"
end

local function in_void_fog(row)
    if row.x == nil or row.y == nil then return false end
    local okF, fog = pcall(require, "bot.evade.voidfog")
    if not okF or type(fog) ~= "table" or type(fog.centers) ~= "table" then return false end
    local now = core.get_update_time()
    local r = tonumber(fog.AmanamusVoidFogRadius) or 50
    for id, c in pairs(fog.centers) do
        if now - c.at > 3000 then
            fog.centers[id] = nil
        elseif (row.x - c.x) ^ 2 + (row.y - c.y) ^ 2 <= r * r then
            return true
        end
    end
    return false
end

-- Interactable encounter objects are not combat targets, even if a threat
-- snapshot labels them as such. Released Essence monsters remain hittable.
function Bot.encounter_blocked(row)
    if not row then return false end
    if require("bot.crystals").blocks(row.id, row.entity) then return true end
    local e = row.entity
    local p = tostring(e and e:get_path() or row.path or ""):gsub("@%d+$", "")
    if p == "Metadata/MiscellaneousObjects/Monolith" or p == "Metadata/MiscellaneousObjects/MiniMonolith" then return true end
    if p:find("Metadata/Terrain/Leagues/Ritual/", 1, true) == 1 then return true end
    if p == "Metadata/Terrain/Gallows/Act1/1_11/Objects/HuntingGroundsRitualAltar"
        or p == "Metadata/Terrain/Gallows/Act1/1_12/Objects/CanopyRitualAltar" then return true end
    return false
end

function Bot.encounter_pause(now, ms)
    Bot.encounter_wait_until = math.max(Bot.encounter_wait_until or 0, now + ms)
end

function Bot.filter(row)
    if not Bot.running or Bot.phase ~= "map" then return true end
    if Bot.encounter_blocked(row) then return false end
    if row.id and ignore.ignored[row.id] then return false end
    if Immune.skip(row) then return false end
    local s = Bot.shelter
    if s and core.get_update_time() < s.till and row.x and Move.dist(row, s) > s.r then return false end
    if row.boss ~= true and row.rarity ~= "unique" and row.x and row.y and Move.fenced(row) then return false end
    if Store.cfg().evade.ignore_fog_targets ~= false and row.boss ~= true and in_void_fog(row) then return false end
    local c = Store.cfg().clearing
    if row.boss == true then return c.kill_bosses ~= false end
    return true
end

local function make_ctx(now, me, area)
    local pos = me:get_position()
    return {
        now = now, me = me, pos = pos, area = area, bot = Bot, cfg = Store.cfg(),
        pilot = Bot.pilot, move = Move, act = Act, tasks = Tasks, map = Bot.map,
        enabled = Bot.enabled, allows = Bot.allows, priority = Bot.priority, mcfg = Bot.mcfg, log_once = log_once,
        event = Bot.event, score = Tasks.score,
    }
end

function Bot.preview_expedition()
    if Bot.running then return false, "the bot is running" end
    local me = core.object_manager.get_local_player()
    local area = core.object_manager.get_current_area()
    local m = Bot.by_id.expedition
    if not me or not area or not m then return false, "not in game" end
    local ok, res, why = pcall(m.preview, make_ctx(core.get_update_time(), me, area))
    if not ok then
        core.log_warning("Bot: expedition preview: " .. tostring(res))
        return false, "error, see the log"
    end
    return res, why
end

local function sub_area(area)
    if not area then return false end
    local id = tostring(area:get_id() or "")
    if id:find("^Abyss_Depths") or id:find("^Abyss_Boss") then return true end
    local low = id:lower()
    if low:find("wildwood", 1, true) or low:find("azmeri", 1, true) then return true end
    local okA, st = pcall(core.league.azmeri.get_state)
    if okA and type(st) == "table" and st.in_wildwood == true then return true end
    local okT, t = pcall(area.get_area_type, area)
    return okT and t == 39
end
Bot.sub_area = sub_area

local function start_map(area, now)
    Bot.map = {
        id = area:get_id(), instance = area:get_instance_id(), name = area:get_name() or area:get_id(), started = now, kills = 0,
        rare_kills = 0, loot = 0, value = 0, value_ex = 0, deaths = 0, exit_reason = nil, entered_at = os.time(),
    }
    Bot.map.story = Bot.story_on()
    Bot.event("entered " .. tostring(Bot.map.name))
    Bot.relog_failed = nil
    local okN, name = pcall(function() return core.object_manager.get_local_player():get_name() end)
    if okN and type(name) == "string" and name ~= "" then pcall(core.storage.set, "bot_char", name) end
end

local function finish_map(reason)
    if not Bot.map or Bot.map.finished then return end
    Bot.map.finished = true
    Bot.map.exit_reason = reason
    if Bot.map.story then return end
    Stats.add_map(Bot.map)
    Bot.session.maps = Bot.session.maps + 1
end

local DODGE_HOLD_MS = 250
local ATTACK_WAIT_MS = 1200
local WALK_FIRST_MS = 900
local BOSS_MEMORY_MS = 1500
local LOW_HOLD_MS = 2500
local FAR_SAFE_CELLS = 100
local HUGE_CELLS = 30
local FAR_STAY_MS = 12000
local FAR_SEARCH_MS = 400
local EVADE_REISSUE_MS = 600
local BOSS_FIGHT_MS = 4000
local RAIN_WAIT_MS = 2500
local RAIN_FREE_MS = 1500
local evading = { cell = nil, until_at = 0, wait_until = 0, boss_at = -math.huge, logged = -math.huge, starts = {}, calm_until = -math.huge }
local EVADE_AHEAD = 60
Bot.patterns = Patterns

local ROLL_DISTANCE = 20

local function roll_spot(pos, toward)
    local dx, dy = toward.x - pos.x, toward.y - pos.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.5 then return nil end
    dx, dy = dx / len, dy / len
    local best, bl = nil, 3
    for step = 0, 18 do
        for _, sign in ipairs(step == 0 and { 1 } or { 1, -1 }) do
            local a = math.rad(step * 10 * sign)
            local c, sn = math.cos(a), math.sin(a)
            local tx, ty = pos.x + (dx * c - dy * sn) * ROLL_DISTANCE, pos.y + (dx * sn + dy * c) * ROLL_DISTANCE
            local okR, r = pcall(core.nav.raycast, { x = pos.x, y = pos.y }, { x = tx, y = ty }, { layer = "walk" })
            if okR and type(r) == "table" and r.blocked == false then
                local g = core.nav.get_danger({ x = math.floor(tx), y = math.floor(ty) })
                local level = (g and g.high and 2) or (g and g.in_danger and 1) or 0
                if level < bl then best, bl = { x = tx, y = ty }, level end
                if level == 0 then return best, 0 end
            end
        end
    end
    return best, bl
end

local DEADLY_FOG = {
    ExpeditionSubArea_VoranaBoss = {
        boss = "Metadata/Monsters/LeagueExpeditionNew/Vorana/Vorana.ao", name = "Vorana",
        centers = { "Metadata/MiscellaneousObjects/ArenaMiddle", "Metadata/Monsters/LeagueExpeditionNew/VoranaShadowStorm" },
        inner = 70, outer = 120,
    },
}
local FOG_MARGIN = 8
local fog = { at = -math.huge, center = nil, on = false, noted = false }

local function fog_center(cfg, boss)
    local bp = boss:get_position()
    for _, path in ipairs(cfg.centers) do
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = path }) or {}) do
            local p = e:get_position()
            if p and (not bp or Move.dist(p, bp) < 200) then return { x = p.x, y = p.y } end
        end
    end
    return nil
end

local function deadly_fog(ctx)
    local cfg = DEADLY_FOG[ctx.area:get_id()]
    if not cfg then
        fog.on, fog.center, fog.noted = false, nil, false
        Move.set_fence(nil)
        return false
    end
    if ctx.now - fog.at > 200 then
        fog.at = ctx.now
        fog.on = false
        for _, boss in ipairs(core.object_manager.get_entities({ ao_path = cfg.boss, max_distance = 400 }) or {}) do
            local okS, sm = pcall(boss.get_state_machine, boss)
            local asleep = okS and type(sm) == "table" and sm.first_aggro == 0
            if boss:is_alive() ~= false and not asleep then
                fog.center = fog_center(cfg, boss) or fog.center
                fog.on = fog.center ~= nil
                if not fog.on then log_once("fog center", "Bot: no arena middle found for the fog of " .. cfg.name) end
            end
        end
    end
    local d = fog.on and Move.dist(ctx.pos, fog.center) or math.huge
    if d > cfg.outer then
        Move.set_fence(nil)
        return false
    end
    Move.set_fence({ x = fog.center.x, y = fog.center.y, r = cfg.inner - FOG_MARGIN, at = ctx.now })
    if not fog.noted then
        fog.noted = true
        core.log("Bot: " .. cfg.name .. " fog: staying within " .. (cfg.inner - FOG_MARGIN) .. " cells of " .. fog.center.x .. "," .. fog.center.y)
    end
    if d <= cfg.inner - FOG_MARGIN / 2 then return false end
    if Act.every("fog_log", 1000, ctx.now) then
        core.log(string.format("Bot: in the deadly fog, %.0f cells from the middle, %.0f%% of life and shield left", d, survive.vitals.share(ctx.me) * 100))
    end
    Bot.status = "leaving the deadly fog"
    if not Move.roll(ctx, fog.center, 900, true) and Act.every("fog_walk", 150, ctx.now) then Move.urgent(ctx, fog.center) end
    return true
end

local function far_cell(ctx)
    local f = evading.search
    if f and ctx.now - f.at < FAR_SEARCH_MS then return f.cell end
    local cell = core.nav.find_safe_cell(ctx.pos, { max_distance = FAR_SAFE_CELLS, reachable = true })
    evading.search = { at = ctx.now, cell = cell }
    return cell
end

local function far_blast(ctx)
    local f = evading.far
    if not f then return false end
    local there = ctx.now < f.till and require("bot.crystals").danger(f.from)
    if there and there.in_danger then return true end
    evading.far = nil
    return false
end

local function rain_ahead(ctx)
    local tid = Bot.pilot.target_id()
    local e = tid and core.object_manager.get_entity(tid)
    if e and e:get_rarity() == "unique" then evading.boss_id, evading.boss_seen = tid, ctx.now end
    if not evading.boss_id or ctx.now - evading.boss_seen > BOSS_FIGHT_MS then return false end
    e = e or core.object_manager.get_entity(evading.boss_id)
    local p = e and e:get_position()
    if not p or not Dangers.ahead(ctx.pos, p) then
        evading.rain_at = nil
        return false
    end
    evading.rain_at = evading.rain_at or ctx.now
    local waited = ctx.now - evading.rain_at
    if waited > RAIN_WAIT_MS then
        if waited > RAIN_WAIT_MS + RAIN_FREE_MS then evading.rain_at = nil end
        return false
    end
    Bot.dodge_until = ctx.now + DODGE_HOLD_MS
    Bot.pilot.interrupt_channel("boss attack")
    Bot.status = "waiting for the attack to end"
    return true
end

local function evade(ctx)
    local e = ctx.cfg.evade
    if not e.enabled then return false end
    local low_shield=Bot.pilot.sand_low_shield and Bot.pilot.sand_low_shield()
    if evading.calm and not Dangers.due then
        evading.calm = false
        return rain_ahead(ctx)
    end
    evading.calm = false
    local d, why = require("bot.crystals").danger(ctx.pos)
    if not d then log_once("evade " .. tostring(why), "Bot: dangers not readable: " .. tostring(why)) end
    -- Native proximity fields from ordinary packs are not actual telegraphed
    -- attacks. Keep Cyclone running through them while defenses remain healthy.
    if d and d.in_danger and d.complete==true and not Dangers.due and not evading.far
        and Bot.pilot.sand_defensive_ready and Bot.pilot.sand_defensive_ready()
        and type(d.sources)=="table" and #d.sources>0 then
        local ordinary=true
        for _,src in ipairs(d.sources) do
            local entity=src.entity or (src.id and core.object_manager.get_entity(src.id))
            local rarity=entity and entity:get_rarity()
            if src.kind~="monster" or (rarity~="normal" and rarity~="white" and rarity~="magic") then ordinary=false;break end
        end
        if ordinary then
            d={in_danger=false,high=false,complete=true,sources={}}
            evading.cell,evading.from,evading.low_since=nil,nil,nil
            if not (Bot.dodge_must and ctx.now<Bot.dodge_must) then Bot.dodge_until=nil end
        end
    end
    if not d or not d.in_danger then
        -- A fresh, clear danger read cancels an obsolete dodge destination.
        -- Far/boss hazards retain their own explicit hold and checks.
        if d and not d.in_danger and not evading.far and not Dangers.due then
            if evading.cell then Move.stop_moving() end
            evading.cell,evading.from,evading.low_since=nil,nil,nil
            if not (Bot.dodge_must and ctx.now<Bot.dodge_must) then Bot.dodge_until=nil end
        end
        if evading.cell and ctx.now < evading.until_at and Move.dist(ctx.pos, evading.cell) > 3 then
            Bot.pilot.interrupt_channel("continued evasion")
            Bot.status = "evading"
            return true
        end
        evading.cell, evading.low_since = nil, nil
        if evading.from and ctx.now < evading.wait_until then
            local there = require("bot.crystals").danger(evading.from)
            if there and there.high then
                Bot.dodge_until = ctx.now + DODGE_HOLD_MS
                Bot.status = "waiting for the attack to end"
                return true
            end
        end
        evading.from = nil
        if far_blast(ctx) then
            Bot.dodge_must = ctx.now + DODGE_HOLD_MS
            Bot.dodge_until = ctx.now + DODGE_HOLD_MS
            Bot.status = "waiting for the attack to end"
            return true
        end
        evading.calm = d ~= nil
        return rain_ahead(ctx)
    end
    if d.high then
        evading.from, evading.wait_until, evading.low_since = { x = ctx.pos.x, y = ctx.pos.y }, ctx.now + ATTACK_WAIT_MS, nil
    elseif not evading.low_since then
        evading.low_since = ctx.now
    end
    local travelling = Move.travelling(ctx.now, ctx.pos)
    if not low_shield and not d.high and not evading.far and (travelling or ctx.now < evading.calm_until) then
        evading.cell = nil
        return false
    end
    if ctx.now - evading.logged > 2000 then
        evading.logged = ctx.now
        local kinds = {}
        for _, src in ipairs(d.sources or {}) do kinds[#kinds + 1] = tostring(src.kind) end
        local note = Dangers.note()
        core.log("Bot: danger (" .. table.concat(kinds, ", ") .. (d.high and ", high" or "") .. ")" .. (note and " " .. note or ""))
    end
    local target = nil
    local tid = Bot.pilot.target_id()
    if tid then target = core.object_manager.get_entity(tid) end
    local unbuffed=Bot.pilot.sand_unbuffed and Bot.pilot.sand_unbuffed()
    local safe
    if (unbuffed and d.high) or low_shield then
        -- A forward dodge or a target-biased evade can roll into the next
        -- pack. Prefer a verified safe retreat with the lowest enemy density.
        local cell=retreat_cell(ctx)
        if cell then safe={x=cell.x,y=cell.y,safe=true} end
    end
    if not safe then
        local evade_target=target
        if unbuffed or low_shield then evade_target=nil end
        safe = (not unbuffed and not low_shield and travelling and Move.safe_ahead(ctx.pos, EVADE_AHEAD))
            or core.nav.find_safe_cell(ctx.pos, { target = evade_target, max_distance = 30, reachable = true })
    end
    if target and d.high and not (safe and safe.safe) then safe = core.nav.find_safe_cell(ctx.pos, { max_distance = 40, reachable = true }) end
    local fight = Tasks.current ~= nil and tostring(Tasks.current.label):find("^Fight ") ~= nil
    local boss_near = fight or target ~= nil and target:get_rarity() == "unique" or evading.boss_seen ~= nil and ctx.now - evading.boss_seen < BOSS_FIGHT_MS
    if (d.high or boss_near or evading.far) and not (safe and safe.safe) then
        safe = far_cell(ctx)
        if safe and safe.safe and not evading.far and Move.dist(ctx.pos, safe) > HUGE_CELLS then
            evading.far = { from = { x = ctx.pos.x, y = ctx.pos.y }, till = ctx.now + FAR_STAY_MS }
            core.log(string.format("Bot: huge attack, leaving for %d,%d (%.0f cells)", safe.x, safe.y, Move.dist(ctx.pos, safe)))
        end
    end
    if not safe or not safe.safe then
        if d.high and Act.every("no_safe_spot", 3000, ctx.now) then
            local rows = {}
            local map = core.nav.get_danger_areas({ center = ctx.pos, radius = FAR_SAFE_CELLS })
            for _, a in ipairs(map and map.areas or {}) do
                local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
                for _, p in ipairs(a.polygon) do x0, y0, x1, y1 = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y) end
                if #rows < 12 then rows[#rows + 1] = string.format("%s%s %.0f,%.0f to %.0f,%.0f", a.kind, a.high and " high" or "", x0, y0, x1, y1) end
            end
            core.log("Bot: no safe spot within " .. FAR_SAFE_CELLS .. " cells of " .. math.floor(ctx.pos.x) .. "," .. math.floor(ctx.pos.y) .. ": " .. table.concat(rows, " | "))
        end
        return false
    end
    if not low_shield and not d.high and not evading.cell and not evading.far then
        local recent = { ctx.now }
        for _, at in ipairs(evading.starts) do
            if ctx.now - at < 8000 then recent[#recent + 1] = at end
        end
        evading.starts = recent
        if #recent >= 3 then
            evading.starts, evading.calm_until = {}, ctx.now + 5000
            core.log("Bot: walked out of the same ground effect three times, staying on the task")
            return false
        end
    end
    local boss = target ~= nil and target:get_rarity() == "unique"
    if e.stay_in_range and not low_shield and not d.high and target then
        local okT, tp = pcall(target.get_position, target)
        local reach = Bot.pilot.reach and Bot.pilot.reach() or 0
        if okT and tp and reach > 0 and Move.dist(safe, tp) > reach then return false end
    end
    if evading.far then Bot.dodge_must = ctx.now + DODGE_HOLD_MS end
    Bot.pilot.interrupt_channel("danger movement")
    if boss then evading.boss_at = ctx.now end
    if d.high or evading.far or ctx.now - evading.boss_at < BOSS_MEMORY_MS and ctx.now - evading.low_since < LOW_HOLD_MS then Bot.dodge_until = ctx.now + DODGE_HOLD_MS end
    local boss_ok = low_shield or not e.dodge_boss_only or boss
    local low_ok = (low_shield or not e.dodge_high_only or (e.dodge_low_near_boss and boss)) and evading.low_since ~= nil and ctx.now - evading.low_since > WALK_FIRST_MS
    if e.dodge and (evading.far or boss_ok and (d.high or low_ok)) and not Dangers.can_walk(ctx.pos, safe) then
        local dr = core.movement.get_dodge_roll()
        if dr and dr.ready and Act.every("dodge", 900, ctx.now) then
            local spot, level = roll_spot(ctx.pos, safe)
            if not spot or level >= 2 and not evading.far then
                Move.urgent(ctx, safe)
                evading.cell, evading.until_at = { x = safe.x, y = safe.y }, ctx.now + 800
                Bot.status = "evading (every roll lands in danger)"
                return true
            end
            if Move.roll(ctx, spot) then
                evading.cell, evading.until_at = { x = safe.x, y = safe.y }, ctx.now + 800
                Bot.status = "dodging"
                return true
            end
            Move.urgent(ctx, safe)
            evading.cell, evading.until_at = { x = safe.x, y = safe.y }, ctx.now + 800
            core.movement.set_dodge_roll_state(true)
            Bot.release_dodge = true
            Bot.status = "dodging"
            return true
        end
    end
    if not evading.cell or Move.dist(evading.cell, safe) > 4 or ctx.now - (evading.sent or 0) > EVADE_REISSUE_MS then
        Move.urgent(ctx, safe)
        evading.sent = ctx.now
        evading.cell, evading.until_at = { x = safe.x, y = safe.y }, ctx.now + 800
    end
    Bot.status = "evading"
    return true
end

local function goals(ctx)
    local clear = Bot.by_id.clear
    if not clear then return false, {} end
    local done, list = clear.complete(ctx)
    if Bot.map then Bot.map.checklist = list end
    return done, list
end

local function story_exit(ctx)
    local story = Bot.by_id.story
    story.refresh(ctx.mcfg("story"))
    if Bot.map.deaths >= (ctx.mcfg("story").deaths or 10) then
        Bot.stop("died " .. Bot.map.deaths .. " times in " .. tostring(Bot.map.name))
        return nil
    end
    return story.need_town(ctx) and "inventory full" or nil
end

local GOAL_MINUTES = { ["Breach Farmer"] = "breach_minutes", ["Abyss Farmer"] = "abyss_minutes" }

function Bot.time_limit()
    local minutes = tonumber(Store.cfg().clearing.time_limit) or 0
    local dm = Store.module("device")
    local own = GOAL_MINUTES[dm.strategy]
    if minutes > 0 and own and not Bot.story_on() then minutes = math.max(minutes, tonumber(dm[own]) or 0) end
    return minutes
end

local function want_exit(ctx)
    if Bot.story_on() then return story_exit(ctx) end
    local c = ctx.cfg.clearing
    local minutes = Bot.time_limit()
    local m = Bot.map
    if m.walled then return "stuck inside a wall" end
    local elapsed = (ctx.now - m.started) / 1000
    local limited = minutes > 0 and tostring(ctx.area:get_id() or ""):find("^Delirium_Act1Town") == nil and ctx.area:get_id() ~= "MapUberBoss_Delirium" and not require("bot.expfarmer").at_barrier(ctx)
    if limited and elapsed > minutes * 60 + 60 then return "time limit (emergency)" end
    if limited and elapsed > minutes * 60 then return "time limit" end
    if m.deaths >= c.max_deaths then return "too many deaths" end
    if m.sub then return nil end
    local ex = Bot.by_id.expedition
    if ex and ex.want_exit and Bot.enabled(ex) then
        local r = ex.want_exit(ctx)
        if r then return r end
    end
    local sp = Bot.by_id.specials
    if sp and sp.want_exit and Bot.enabled(sp) then
        local r = sp.want_exit(ctx)
        if r then return r end
    end
    local done = goals(ctx)
    if done then
        m.done_since = m.done_since or ctx.now
        if sp and Bot.enabled(sp) and sp.stone_pending(ctx, m.done_since) then return nil end
        if Bot.unwalk_since and ctx.now - Bot.unwalk_since < 15000 then return nil end
        if ctx.now - m.started > 3000 and ctx.now - m.done_since >= 1000 then return "map done" end
        return nil
    end
    m.done_since = nil
    if c.leave_when_full then
        local okF, free = pcall(core.inventory.get_free_cells, "main")
        if not (okF and type(free) == "number" and free > 0) then
            local okS, cell, why = pcall(core.inventory.find_space, 1, 1, "main")
            if okS and cell == nil and why == nil then return "inventory full" end
        end
    end
    return nil
end

local function stat(me, key)
    local ok, v = pcall(me.get_stat, me, key)
    return ok and type(v) == "number" and v or 0
end

local EXIT_GAP_MS = 3000
local exit_state = { bad = {}, sealed_since = nil, blocked_since = nil }
Bot.relogging = nil

-- Server instance IDs survive a relog; the client world serial and map_new do not.
-- Persist the failed instance so a plugin reload cannot grant another full map timer.
function Bot.exit_guard_get()
    if not Bot.exit_guard_loaded then
        Bot.exit_guard_loaded=true
        local ok,g=pcall(core.storage.get,"map_exit_recovery_v2")
        if ok and type(g)=="table" and g.instance and g.name then Bot.exit_guard=g end
    end
    return Bot.exit_guard
end

function Bot.exit_guard_save(g)
    Bot.exit_guard_loaded=true; Bot.exit_guard=g
    pcall(core.storage.set,"map_exit_recovery_v2",g)
end

local function start_relog(ctx, why)
    if Bot.story_on() then
        if Bot.map and (Bot.map.relogs or 0)>=1 then Bot.stop("could not leave the map ("..why..")"); return end
        if Bot.map then Bot.map.relogs=(Bot.map.relogs or 0)+1 end
        Bot.relogging={at=ctx.now,why=why,name=ctx.me:get_name()}
        Bot.event("relogging: "..why)
        return
    end
    local instance=ctx.area:get_instance_id()
    local name=ctx.me:get_name()
    local g=Bot.exit_guard_get()
    if g and g.instance==instance and g.name==name then return end
    if not instance or not name then Bot.stop("map exit: instance or character unreadable"); return end
    if Bot.map then Bot.map.relogs = (Bot.map.relogs or 0) + 1 end
    Bot.exit_guard_save({instance=instance, name=name, area=ctx.area:get_id(), reason=why,
        started=Bot.map and Bot.map.entered_at or os.time(), phase="relog"})
    Move.release_all(); Move.reset()
    Bot.relogging = { at = ctx.now, why = why, name = name, map_exit=true }
    Bot.event("relogging: " .. why)
end

-- Town-only recovery requested by Currency Exchange. Keep the existing
-- session alive (do not toggle or restart Mapbot) throughout selection/loading.
function Bot.request_exchange_relog(ctx, why)
    if not Bot.running or Bot.relogging or not ctx or not ctx.me or not ctx.area
        or not (ctx.area:is_hideout() or ctx.area:is_town()) then return false end
    local name=ctx.me:get_name()
    if type(name)~="string" or name=="" then return false end
    Move.release_all()
    Move.reset()
    pcall(core.game_ui.close_panels)
    Bot.relog_failed=false
    Bot.relogging={at=ctx.now,why=why,name=name,exchange=true}
    Bot.status="Currency Exchange: relogging to refresh prices"
    Bot.event("Currency Exchange: relogging "..name.." ("..tostring(why)..")")
    return true
end

local function poll_relog(now)
    local r = Bot.relogging
    if not r then return false end
    local stage = core.get_stage()
    if r.hold_until and os.time()<r.hold_until then
        if stage==core.stage.CHARACTER_SELECT then
            r.at=now
            Bot.status="failed map: waiting for instance expiry ("..math.ceil((r.hold_until-os.time())/60).." min)"
            return true
        elseif stage==core.stage.IN_GAME and not core.is_loading() then
            if Act.every("map_exit_hold_logout",3000,now) then
                local ok,why=core.logout({mode="character_select"})
                core.log("Bot: failed map expiry logout -> "..tostring(ok).." "..tostring(why))
            end
        elseif stage==core.stage.LOGIN then r.at=now; return true end
        if now-r.at<90000 then return true end
    elseif r.hold_until then
        r.hold_until=nil; r.at=now
        local g=Bot.exit_guard_get()
        if g and g.phase=="expiry" then g.phase="final"; g.escape_at=nil; Bot.exit_guard_save(g) end
    end
    if now - r.at > 90000 then
        Bot.relogging = nil
        Bot.relog_failed = true
        Bot.stop("relog did not finish")
        return true
    end
    if stage==core.stage.LOADING or core.is_loading() then return true end
    if r.ticket ~= nil and stage == core.stage.CHARACTER_SELECT then
        local okP, whyP = core.login.play(type(r.ticket) == "string" and r.ticket or nil)
        Bot.status = "relogging (" .. tostring(okP and "entering" or whyP) .. ")"
        if okP then
            if r.exchange or r.map_exit then r.entered=true; r.ticket=nil else Bot.relogging=nil; Bot.event("relog done") end
        end
        return true
    end
    if stage == core.stage.CHARACTER_SELECT and r.name then
        if not Act.every("relog_enter", 3000, now) then return true end
        local okC, chars = pcall(core.login.get_characters)
        local row = nil
        for _, ch in ipairs(okC and type(chars) == "table" and chars or {}) do
            if ch.name == r.name then row = ch end
        end
        local okS, whyS = false, "character not listed"
        local okD, whyD = core.login.relog(r.name)
        if okD or whyD == "pending" then
            core.log("Bot: relog: entering " .. r.name .. " directly -> " .. tostring(okD) .. " " .. tostring(whyD))
            r.entered = r.entered or okD == true
            Bot.status = "relogging (entering " .. r.name .. ")"
            return true
        end
        if whyD ~= r.direct_why then
            r.direct_why = whyD
            core.log("Bot: relog: direct entry refused: " .. tostring(whyD) .. ", listed " .. tostring(row ~= nil) .. ", league " .. tostring(row and row.league))
        end
        local picked = row ~= nil and (row.selected or r.picked == true)
        if row and not picked then
            okS, whyS = core.login.select(r.name)
            r.picked = okS == true
        elseif row then
            okS, whyS = core.login.play()
            if not okS and whyS == "nothing_selected" and r.picked == true then
                okS, whyS = core.input.press_key(0x0D)
                whyS = whyS or "with the enter key"
            end
            if okS or whyS ~= "not_focused" then r.picked = false end
        end
        if whyS == "not_focused" then
            r.at = now
            Bot.status = "cannot enter the game: another window is in front"
            log_once("relog_focus", "Bot: relog: waiting for the game window to come to the front")
            return true
        end
        core.log("Bot: relog: " .. (picked and "entering" or "selecting") .. " " .. r.name .. " -> " .. tostring(okS) .. " " .. tostring(whyS))
        Bot.status = "relogging (entering " .. r.name .. ")"
        r.entered = r.entered or (picked and okS == true)
        return true
    end
    if r.entered then
        if stage == core.stage.IN_GAME and not core.is_loading() then
            local me = core.object_manager.get_local_player()
            local name = me and me:is_valid() and me:get_name() or nil
            if not name then return true end
            Bot.relogging = nil
            if r.name and name ~= r.name then
                Bot.stop("relog entered the wrong character " .. tostring(name))
                return true
            end
            Bot.event(r.exchange and "Currency Exchange: same character re-entered, Mapbot still running" or "relog done")
        end
        return true
    end
    local ok, why = core.login.relog()
    if not ok and why == "already_logging_out" and stage == core.stage.IN_GAME and r.ticket == nil then
        r.stuck_since = r.stuck_since or now
        if now - r.stuck_since > 5000 then
            local okL, ticket = core.logout()
            if okL then
                r.ticket = ticket or true
                Bot.event("relog: logging out directly")
            elseif Act.every("relog_exit", 15000, now) then
                local okE, whyE = core.chat.command("exit", nil, { direct = true, confirm = true })
                core.log("Bot: relog: logout stuck, /exit to the character selection -> " .. tostring(okE) .. " " .. tostring(whyE))
            end
        end
    end
    Bot.status = "relogging (" .. tostring(ok and "entering" or why) .. ")"
    if ok then
        if r.exchange or r.map_exit then r.entered=true else Bot.relogging=nil; Bot.event("relog done") end
    elseif why ~= "pending" and why ~= "already_logging_out" and why ~= "not_in_game" then
        core.log_warning("Bot: relog refused: " .. tostring(why))
    end
    return true
end

local function town_run_possible(ctx)
    local c = ctx.cfg.clearing
    if c.town_when_full == false then return false end
    if stat(ctx.me, "disable_player_portals") >= 1 then return false end
    if (Bot.map.town_runs or 0) >= 2 then return false end
    local left = core.map.get_portals_left()
    return type(left) == "number" and left >= 1
end

local function leave_without_portal(ctx, reason)
    local in_arena = stat(ctx.me, "in_active_boss_arena") == 1
    if not in_arena then exit_state.sealed_since = nil end
    for _, e in ipairs(core.object_manager.get_entities({ kind = "portal", max_distance = 150 }) or {}) do
        local id = e:get_id()
        if id and not exit_state.bad["p" .. id] and e:is_targetable() == true then
            local st = Act.interact(ctx, e, "exit_any_portal:" .. id, { retry_ms = 1500 })
            if st == "fail" then
                exit_state.bad["p" .. id] = true
            else
                Bot.status = "leaving through a portal (" .. reason .. ", " .. st .. ")"
                return true
            end
        end
    end
    local best, bd = nil, math.huge
    for _, cp in ipairs(core.checkpoints.get_known() or {}) do
        local key = "c" .. tostring(cp.id)
        if not exit_state.bad[key] then
            local d = Move.dist(ctx.pos, cp)
            if d < 20 then
                exit_state.bad[key] = true
            elseif d < bd then
                best, bd = cp, d
            end
        end
    end
    if best then
        local st = Move.to(ctx, { x = best.x, y = best.y }, "exit_checkpoint:" .. tostring(best.id), { near = 8 })
        if st == "fail" or st == "arrived" then exit_state.bad["c" .. tostring(best.id)] = true end
        Bot.status = "portals are disabled here, walking to a checkpoint (" .. reason .. ")"
        return true
    end
    if in_arena then
        exit_state.sealed_since = exit_state.sealed_since or ctx.now
        if ctx.now - exit_state.sealed_since < 10000 then
            Bot.status = "sealed in the boss arena"
            return true
        end
    end
    return false
end

local unwalk = { since = nil, terrain = nil, area = nil, at = -math.huge }

local function off_grid(ctx)
    local id = ctx.area:get_id()
    if unwalk.area ~= id or ctx.now - unwalk.at > 5000 then
        unwalk.area, unwalk.at = id, ctx.now
        local okT, t = pcall(ctx.area.get_terrain, ctx.area)
        unwalk.terrain = okT and type(t) == "table" and t or nil
    end
    local t = unwalk.terrain
    if not t or not t.is_walkable then return false end
    local okW, w = pcall(t.is_walkable, math.floor(ctx.pos.x), math.floor(ctx.pos.y))
    return okW and w == false
end

local WALL_MS = 6000
local WALL_MOVED = 3
local WALL_PANEL_MS = 8000
local WALL_CHECKPOINT_MS = 16000
local WALL_LEAVE_MS = 45000

local function wall_checkpoint(ctx, w)
    if w.no_checkpoint then return false end
    w.checkpoint_at = w.checkpoint_at or ctx.now
    local tried = ctx.now - w.checkpoint_at
    local best, bd = nil, math.huge
    for _, c in ipairs(core.checkpoints.get_known() or {}) do
        local d = Move.dist(ctx.pos, c)
        if d < bd then best, bd = c, d end
    end
    if not best or tried > WALL_CHECKPOINT_MS then
        w.no_checkpoint = true
        core.log("Bot: stuck inside a wall, the checkpoint does not help")
        Act.close_panels(ctx.now)
        return false
    end
    Bot.wall_panel_until = ctx.now + 3000
    Bot.status = "unstuck: using the checkpoint"
    if core.checkpoints.is_panel_open() == true or tried > WALL_PANEL_MS then
        if Act.every("wall_travel", 1500, ctx.now) then
            local r, why = core.checkpoints.travel(best.id)
            core.log(string.format("Bot: stuck inside a wall at %.0f,%.0f, travelling to the checkpoint at %d,%d: %s", ctx.pos.x, ctx.pos.y, best.x, best.y, r and "sent" or tostring(why)))
        end
        return true
    end
    if Act.every("wall_checkpoint", 1500, ctx.now) then
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Checkpoints/Checkpoint", max_distance = 60 }) or {}) do
            Act.send_interact(e)
            break
        end
    end
    return true
end

local function leave_wall(ctx)
    local w = unwalk.from
    if not w or Move.dist(w, ctx.pos) > WALL_MOVED then
        unwalk.from = { x = ctx.pos.x, y = ctx.pos.y, at = ctx.now }
        return false
    end
    if ctx.now - w.at < WALL_MS then return false end
    if wall_checkpoint(ctx, w) then return true end
    local status, note = Bot.by_id.loot.portal_run(ctx, "stuck inside a wall")
    if status ~= "running" then
        log_once("wall " .. tostring(note), "Bot: stuck inside a wall, no way out by portal: " .. tostring(note))
        if ctx.now - w.at > WALL_LEAVE_MS then Bot.map.walled = true end
        return Bot.map.walled ~= true
    end
    if not w.told then
        w.told = true
        core.log(string.format("Bot: stuck inside a wall at %.0f,%.0f, leaving through a portal and coming back", ctx.pos.x, ctx.pos.y))
        for key in pairs(Tasks.blacklist) do
            if tostring(key):find("^loot:") or tostring(key):find("^breach:") then Tasks.blacklist[key], Tasks.failed[key], Tasks.path_fails[key], Tasks.waiting[key] = nil, nil, nil, nil end
        end
    end
    Bot.status = "unstuck: leaving through a portal (" .. tostring(note) .. ")"
    return true
end

local function unstuck(ctx)
    if not off_grid(ctx) then
        unwalk.since, unwalk.from = nil, nil
        Bot.unwalk_since = nil
        return false
    end
    unwalk.since = unwalk.since or ctx.now
    Bot.unwalk_since = unwalk.since
    if leave_wall(ctx) then return true end
    if ctx.now - unwalk.since < 500 or ctx.now - unwalk.since > 15000 or Bot.pilot.casting() then return false end
    local t = unwalk.terrain
    local x, y = math.floor(ctx.pos.x), math.floor(ctx.pos.y)
    local c = nil
    for dx = -1, 1 do
        for dy = -1, 1 do
            if not c and (dx ~= 0 or dy ~= 0) then
                local okW, w = pcall(t.is_walkable, x + dx, y + dy)
                if okW and w then c = { x = ctx.pos.x + dx * 50, y = ctx.pos.y + dy * 50 } end
            end
        end
    end
    c = c or core.nav.find_walkable_cell(ctx.pos.x, ctx.pos.y, 25)
    if not c then return false end
    if Act.every("unstuck", 700, ctx.now) then
        Move.reset()
        Move.urgent(ctx, c)
        core.log(string.format("Bot: unstuck move towards %.0f,%.0f", c.x, c.y))
    end
    Bot.status = "unstuck: stepping off an unwalkable spot"
    return true
end

local CLEAR_BEFORE_PORTAL = 60

local function enemies_near(range)
    local n = 0
    for _, r in ipairs(require("snapshot").threats({ range = range, limit = 20 }) or {}) do
        if require("snapshot").attackable_row(r)
            and not (r.id and Bot.is_ignored(r.id)) and not Bot.encounter_blocked(r) then n += 1 end
    end
    return n
end

local function ritual_running()
    local okS, s = pcall(core.league.ritual.get_state)
    return okS and type(s) == "table" and s.in_ritual == true
end

local function exit_map(ctx, reason)
    Bot.phase = "map"
    local urgent = reason == "too many deaths" or reason == "time limit (emergency)"
    if not urgent and ritual_running() then
        Bot.status = "finishing the ritual before leaving"
        return
    end
    local hold = Bot.exit_hold
    if not hold or ctx.now - hold.seen > 3000 then
        hold = { since = ctx.now, seen = ctx.now, hp = math.huge, hp_at = ctx.now }
        Bot.exit_hold = hold
    end
    hold.seen = ctx.now
    local fast = ctx.cfg.clearing.objectives_only == true
    local stale = ctx.now - hold.hp_at > (fast and 1500 or 8000) or ctx.now - hold.since > (fast and 6000 or 45000)
    hold.gave_up = hold.gave_up or stale
    if not urgent and not hold.gave_up and (Bot.pilot.target_id() or enemies_near(CLEAR_BEFORE_PORTAL) > 0) then
        local sum = 0
        for _, r in ipairs(require("snapshot").threats({ range = CLEAR_BEFORE_PORTAL, limit = 20 }) or {}) do
            sum = sum + (tonumber(r.health_percent) or 100)
        end
        if sum < hold.hp - 1 then hold.hp, hold.hp_at = sum, ctx.now end
        Bot.status = "killing what is left before leaving (" .. reason .. ")"
        local tid = Bot.pilot.target_id()
        local te = tid and core.object_manager.get_entity(tid)
        local tp = te and te:get_position()
        if tp and ctx.now - hold.hp_at > 2500 then
            Move.to(ctx, tp, "leftover:" .. tostring(tid), { near = math.max(4, Bot.pilot.reach() * 0.4) })
        end
        if not tid then
            local best = nil
            for _, r in ipairs(require("snapshot").threats({ range = CLEAR_BEFORE_PORTAL, limit = 20 }) or {}) do
                if require("snapshot").attackable_row(r) and not (r.id and Bot.is_ignored(r.id)) and not Bot.encounter_blocked(r) then
                    if not best or r.distance < best.distance then best = r end
                end
            end
            if best then Move.to(ctx, { x = best.x, y = best.y }, "leftover:" .. tostring(best.id), { near = math.max(4, Bot.pilot.reach() * 0.5) }) end
        end
        return
    end
    if reason == "inventory full" and not Bot.map.resume and town_run_possible(ctx) then
        Bot.map.resume = true
        Bot.map.town_runs = (Bot.map.town_runs or 0) + 1
        Bot.event("inventory full, going to town and coming back")
    end
    if not Bot.map.resume then finish_map(reason) end
    -- Even a portal or checkpoint returning 'running' forever must not keep
    -- resetting the exit watchdog. This is the first exit, not the relog guard.
    Bot.map.exit_started=Bot.map.exit_started or ctx.now
    if not Bot.story_on() and ctx.now-Bot.map.exit_started>120000 then
        Bot.map.resume=false; finish_map(reason)
        start_relog(ctx,"exit attempts exceeded 120s ("..reason..")")
        return
    end
    local portal = Act.own_portal(ctx.me, 60)
    if portal then
        exit_state.blocked_since = nil
        local st = Act.interact(ctx, portal, "exit_portal")
        Bot.status = "leaving: " .. reason .. " (" .. st .. ")"
        return
    end
    if core.map.get_portals_left() == 0 and Bot.map.resume then
        Bot.map.resume = false
        finish_map(reason)
    end
    if exit_state.asked_map ~= Bot.map or ctx.now - (exit_state.asked_at or -math.huge) > EXIT_GAP_MS then
        exit_state.asked_map, exit_state.asked_since, exit_state.blocked_since = Bot.map, ctx.now, nil
    end
    exit_state.asked_at = ctx.now
    if stat(ctx.me, "disable_player_portals") >= 1 or ctx.now - exit_state.asked_since > 20000 then
        Bot.map.resume = false
        finish_map(reason)
        if leave_without_portal(ctx, reason) then
            exit_state.blocked_since = nil
            return
        end
        exit_state.blocked_since = exit_state.blocked_since or ctx.now
        if ctx.now - exit_state.blocked_since > 20000 then
            start_relog(ctx, "no way out of the map (" .. reason .. ")")
            return
        end
        Bot.status = "no portal, no checkpoint, waiting (" .. reason .. ")"
        return
    end
    Act.open_portal(ctx.now, ctx.cfg.movement.portal_key)
    Bot.status = "opening a portal (" .. reason .. ")"
end

-- Independent progress watchdog: runs BEFORE dodge/survival/task early-return paths.
-- Never uses a changing status string or an accepted command as proof of progress.
function Bot.idle_reset()
    Bot.encounter_wait_until = nil
    Bot.idle_watch_state = nil
end

function Bot.idle_stage(w, now, dodge_stall)
    local elapsed = now - w.since
    if w.exiting then return now - w.exit_at >= 45000 and "stop" or "exit" end
    if elapsed >= 90000 then return "stop" end
    if elapsed >= 60000 then return "exit" end
    if now - (w.tried_at or -math.huge) < 10000 then return nil end
    if elapsed >= (dodge_stall and 5000 or 20000) or (w.tries or 0) > 0 then
        return (w.tries or 0) == 0 and "reset" or "roll"
    end
    return nil
end

function Bot.idle_watch(ctx)
    if Bot.map_new or not Bot.map or Bot.phase ~= "map" or Bot.story_on() or Bot.holding_still
        or Bot.pilot.casting() or Bot.shelter and ctx.now < Bot.shelter.till
        or tostring(Bot.status):find("waiting for manual exit", 1, true) then
        Bot.idle_reset(); return false
    end
    local now, pos, map = ctx.now, ctx.pos, Bot.map
    if map.route_recovery then return false end
    local w = Bot.idle_watch_state
    if w and w.pause_until and now < w.pause_until then return true end
    if w and now - w.seen > 2000 then w = nil end
    if w and w.area == ctx.area:get_id() and w.map == map and now - w.sample_at < 500 then
        w.seen = now
        return w.exiting == true and w.exit_safe == true
    end
    local okA, arena = pcall(ctx.me.get_stat, ctx.me, "in_active_boss_arena")
    local okB, bar = pcall(core.game_ui.get_boss_bar)
    local task = Tasks.current
    -- Explicit encounter waits and active boss phases must not be mistaken for hangs.
    if (okA and (arena == true or type(arena) == "number" and arena > 0))
        or (okB and bar and bar.visible == true)
        or (task and tostring(task.label):find("^Fight "))
        or ritual_running() then
        Bot.idle_reset(); return false
    end
    if task and Tasks.observe(task,ctx) then
        Move.stop_moving()
        Tasks.defer(task,ctx,"15s without objective progress")
        Bot.essence_focus=nil
        Bot.idle_watch_state=nil
        return false
    end
    local tid = Bot.pilot.target_id()
    local target = tid and core.object_manager.get_entity(tid)
    local okH, hp = false, nil
    if target then okH, hp = pcall(target.get_health, target) end
    hp = okH and tonumber(hp) or nil
    local completed = 0
    for _ in pairs(Tasks.done) do completed += 1 end
    local changed = not w or w.area ~= ctx.area:get_id() or w.map ~= map
    -- While approaching a sealed crystal, movement away and back is not progress.
    local essence = Bot.essence_focus
    local distance = essence and Move.dist(pos, essence)
    local same_essence = not changed and essence and w.essence_id == essence.id
    local moved = not changed and (same_essence and (distance < (w.essence_best or math.huge)-3 or (essence.clicks or 0) > (w.essence_clicks or 0))
        or not same_essence and Move.dist(pos, w.anchor) >= 4)
    local progressed = not changed and (moved or map.kills ~= w.kills or map.loot ~= w.loot
        or completed > w.completed or (tid and w.tid == tid and hp and w.hp and hp < w.hp))
    if changed or (progressed and not w.exiting) then
        w = { area = ctx.area:get_id(), map = map, anchor = {x=pos.x,y=pos.y}, since = now, tries = 0 }
        Bot.idle_watch_state = w
    end
    w.seen, w.sample_at, w.tid, w.hp = now, now, tid, hp
    w.kills, w.loot, w.completed = map.kills, map.loot, completed
    if essence then
        w.essence_best = w.essence_id == essence.id and math.min(w.essence_best or distance,distance) or distance
        w.essence_id, w.essence_clicks = essence.id, essence.clicks or 0
    else w.essence_id, w.essence_best, w.essence_clicks = nil,nil,nil end
    local status = tostring(Bot.status)
    local dodge_stall = status:find("dodging", 1, true) or status:find("evading", 1, true)
        or status:find("waiting for the attack to end", 1, true)
    local action = Bot.idle_stage(w, now, dodge_stall ~= nil)
    if not action then return false end

    local okD, danger = pcall(require("bot.crystals").danger, pos)
    local safe_here = okD and type(danger) == "table" and danger.in_danger == false and not Dangers.due
    local clear_here = not tid
    for _, row in ipairs(require("snapshot").threats({range=80, limit=30}) or {}) do
        if row.health_percent == nil or row.health_percent > 0 then clear_here = false; break end
    end
    -- Exiting an abandoned map must use the normal portal/exit machinery, never
    -- bypass a visible boss, ritual, sub-area, active danger or manual exit policy.
    if action == "exit" then
        local device = Store.module("device")
        w.exit_safe = clear_here and safe_here and not map.sub
            and not (device.strategy == "Manual Map Clearer" and device.manual_exit == false)
        if w.exit_safe then
            if not w.exiting then
                w.exiting, w.exit_at = true, now
                Bot.event("idle watchdog: no progress for 60 s; recovering via normal map exit")
            end
            exit_map(ctx, "idle watchdog")
            return true
        end
        -- Cannot safely exit yet; continue escape attempts, but respect their cooldown.
        if w.exiting then return false end
        if now - (w.tried_at or -math.huge) < 10000 then return false end
        action = "roll"
    end
    if action == "stop" then
        -- A bounded failure is preferable to infinite idling or a continuous restart loop.
        Bot.stop("idle watchdog")
        return true
    end
    w.tried_at, w.tries = now, (w.tries or 0) + 1
    Bot.event(string.format("idle watchdog: %.1f s no progress, attempt %d (%s)", (now-w.since)/1000, w.tries, action))
    -- Refresh movement planning without discarding completed tasks or clearing real danger shapes.
    Move.sprint_stop("idle watchdog")
    Move.stop_moving()
    Move.stop_roll()
    Move.reset()
    Tasks.current = nil
    Tasks.reset_costs()
    Tasks.reopen()
    Bot.door_search = true
    if safe_here then
        evading = { cell=nil, until_at=0, wait_until=0, boss_at=-math.huge, logged=-math.huge, starts={}, calm_until=-math.huge }
        Bot.dodge_until, Bot.dodge_must = nil, nil
        survive.dest, survive.flee_cell = nil, nil
    end
    if action == "reset" and safe_here then
        Bot.status = "idle recovery: refreshing objectives"
        return false
    end
    -- Try safe, reachable landings in several directions; never blindly roll into a wall or hazard.
    for _, deg in ipairs({0,90,180,270,45,135,225,315}) do
        local angle = math.rad(deg + (w.tries % 4) * 45)
        local wanted = {x=pos.x+20*math.cos(angle),y=pos.y+20*math.sin(angle)}
        local okC, cell = pcall(core.nav.find_walkable_cell, wanted.x, wanted.y, 4, {reachable=true})
        if okC and cell and Move.dist(pos,cell) >= 10 and not Move.fenced(cell) then
            local okR, ray = pcall(core.nav.raycast,pos,cell,{layer="walk"})
            local okG, g = pcall(core.nav.get_danger,cell)
            if okR and ray and ray.blocked == false and okG and g and g.in_danger == false then
                local roll, level = roll_spot(pos,cell)
                local dr = core.movement.get_dodge_roll()
                local sent = dr and dr.ready and roll and level == 0 and not Move.fenced(roll) and Move.roll(ctx,roll,nil,true)
                if not sent then sent = Move.urgent(ctx,cell) end
                if sent then
                    w.pause_until = now+900
                    Bot.hold_combat_until = now+900
                    Bot.status = "idle recovery: moving to a safe cell"
                    return true
                end
            end
        end
    end
    Bot.status = "idle recovery: no verified safe cell, replanning"
    return false
end
local function dodge(ctx)
    if Patterns then
        local okU, errU = pcall(Patterns.update, ctx, ctx.cfg.evade)
        if not okU then log_once("patterns", "Bot: evade patterns error: " .. tostring(errU)) end
    end
    local okD, errD = pcall(Dangers.update, ctx, ctx.cfg.evade)
    if not okD then log_once("dangers", "Bot: danger radar error: " .. tostring(errD)) end
    local sp = Bot.by_id.specials
    if sp and sp.hold_still then
        local okH, hold = pcall(sp.hold_still, ctx)
        if okH and hold then
            if not Bot.holding_still then Move.stop_moving() end
            Bot.holding_still = true
            Bot.status = "standing still (Ritual of Meditation)"
            return true
        end
        Bot.holding_still = false
    end
    return evade(ctx)
end

function Bot.dodge_first(ctx)
    local m = Bot.map
    if Bot.phase ~= "map" or not m or Bot.map_new then return false end
    ctx.dodged = true
    if survive.strike_now(ctx, enemies_near) then return true end
    local away = dodge(ctx)
    if away then
        survive.jam(ctx, enemies_near)
        survive.dest, survive.flee_cell = nil, nil
        survive.pos, survive.still_at = { x = ctx.pos.x, y = ctx.pos.y }, ctx.now
    end
    return away
end

-- Track repeated failed routes by physical location, not changing task IDs.
-- Small movements against a sealed boss gate must not reset this watchdog.
local function route_blocked(ctx, task, status, note)
    local m=Bot.map
    if not m or m.sub or Bot.story_on() or not task or not task.module or task.module.id~="clear"
        or (task.kind~="explore" and task.kind~="goto" and task.kind~="icon") then return end
    local why=tostring(note or "")
    if (status~="fail" and status~="defer") or not (Tasks.path_blocked(why) or why:find("stuck",1,true)
        or why:find("going back and forth",1,true) or why:find("no_path",1,true)) then return end
    local w=m.route_block
    if not w or Move.dist(ctx.pos,w)>30 or ctx.now-w.last>60000 then
        w={x=ctx.pos.x,y=ctx.pos.y,at=ctx.now,n=0};m.route_block=w
    end
    w.n+=1;w.last=ctx.now
    w.tiles=w.tiles or {}
    w.keys=w.keys or {}
    if task.tile_id then w.tiles[task.tile_id]=true end
    if task.key then w.keys[task.key]=true end
    if w.n>=3 and ctx.now-w.at>=10000 and not m.route_recovery then
        m.route_recovery={x=w.x,y=w.y,at=ctx.now,phase="doors",tiles=w.tiles,keys=w.keys}
        Bot.event("repeated blocked routes near "..math.floor(w.x)..","..math.floor(w.y).."; checking exits")
        Bot.door_search=true
        Move.stop_moving(); Move.reset(); Tasks.reset_costs(); Tasks.reopen()
    end
end

local function reopen_blocked_tasks(r)
    if not r then return end
    Bot.by_id.clear.reopen_failed_tiles(r.tiles)
    for key in pairs(r.keys or {}) do
        for _,t in ipairs({Tasks.done,Tasks.blacklist,Tasks.failed,Tasks.waiting,Tasks.path_fails,Tasks.no_way,Tasks.deferred}) do t[key]=nil end
    end
    Tasks.reset_costs()
end

local function recover_blocked_route(ctx)
    local m=Bot.map
    local r=m and m.route_recovery
    if not r or m.sub or Bot.story_on() then return false end
    if Move.dist(ctx.pos,r)>35 then
        m.route_recovery,m.route_block=nil,nil
        reopen_blocked_tasks(r)
        Bot.event("blocked route recovery: moved away from the obstruction")
        if core.checkpoints.is_panel_open()==true then Act.close_panels(ctx.now) end
        return false
    end
    local okB,bar=pcall(core.game_ui.get_boss_bar)
    local boss_dead=Bot.by_id.clear and Bot.by_id.clear.boss_state()=="dead"
    local okA,active=pcall(function() return ctx.me:get_stat("in_active_boss_arena") end)
    if not okB or (bar and bar.visible==true) or ritual_running()
        or ((active==true or (tonumber(active) or 0)>0) and not boss_dead) then
        m.route_recovery,m.route_block=nil,nil
        return false
    end
    if ctx.cfg.movement and Store.module("device").strategy=="Manual Map Clearer" and Store.module("device").manual_exit==false then
        m.route_recovery,m.route_block=nil,nil
        return false
    end
    if r.phase=="doors" then
        if ctx.now-r.at<10000 then return false end
        r.phase,r.at="checkpoint",ctx.now
        Move.stop_moving(); Move.reset(); Tasks.current=nil
    end
    if enemies_near(60)>0 or Bot.pilot.target_id() then return false end
    if r.phase=="checkpoint" then
        local best,bd=nil,math.huge
        for _,cp in ipairs(core.checkpoints.get_known() or {}) do
            local d=Move.dist(ctx.pos,cp)
            if cp.id and d>65 and d<bd then best,bd=cp,d end
        end
        if best and ctx.now-r.at<11000 then
            if core.checkpoints.is_panel_open()==true then
                if Act.every("route_checkpoint_travel",2000,ctx.now) then
                    local ok,why=core.checkpoints.travel(best.id)
                    core.log("Bot: blocked route checkpoint recovery -> "..tostring(ok).." "..tostring(why))
                end
                Bot.status="blocked exit: travelling to another checkpoint"
                return true
            end
            local nearest,nd=nil,math.huge
            for _,e in ipairs(core.object_manager.get_entities({has_type="checkpoint",max_distance=45}) or {}) do
                local p=Act.position(e)
                if p and Move.dist(ctx.pos,p)<nd then nearest,nd=e,Move.dist(ctx.pos,p) end
            end
            if nearest then
                if Act.every("route_checkpoint_open",800,ctx.now) then
                    Act.interact(ctx,nearest,"route_checkpoint_open",{force=true,retry_ms=800})
                end
                Bot.status="blocked exit: opening checkpoint travel"
                return true
            end
        end
        Act.close_panels(ctx.now)
        r.phase,r.at="portal",ctx.now
    end
    if r.phase=="portal" then
        if (m.route_reentries or 0)<1 and ctx.now-r.at<18000 then
            local res,note=Bot.by_id.loot.portal_run(ctx,"blocked exit recovery")
            if res=="running" then
                if m.resume then m.route_reentries=1 end
                Bot.status="blocked exit: portal re-entry ("..tostring(note)..")"
                return true
            end
        elseif m.resume and ctx.now-r.at<18000 then
            local res,note=Bot.by_id.loot.portal_run(ctx,"blocked exit recovery")
            if res=="running" then Bot.status="blocked exit: taking recovery portal ("..tostring(note)..")";return true end
        end
        m.resume=false
        r.phase,r.at="leave",ctx.now
        Bot.event("blocked exit recovery: no usable route; leaving map after bounded attempts")
    end
    if r.phase=="leave" then
        exit_map(ctx,"blocked boss room or map exit")
        return true
    end
    return false
end

-- While the disk is absent, the combat rotation owns movement. Do not let a
-- distant rare, chest, encounter or exploration goal drag the player through
-- several packs before the first successful melee hit.
local function sand_opening_move(ctx)
    if Bot.story_on() or not Bot.pilot.sand_unbuffed or not Bot.pilot.sand_unbuffed()
        or not Bot.pilot.sand_opening_target then
        if Bot.map then Bot.map.sand_opening=nil end
        return false
    end
    local target=Bot.pilot.sand_opening_target()
    if not target or Move.fenced(target) then return false end
    local d=Move.dist(ctx.pos,target)
    if d>65 then return false end
    local s=Bot.map.sand_opening
    if not s or s.id~=target.id then
        s={id=target.id,at=ctx.now,best=d,progress=ctx.now}
        Bot.map.sand_opening=s
        core.log("Bot: Glory opener owns movement: target "..tostring(target.id).." at "..string.format("%.0f",d).." cells")
    end
    if d<s.best-2 then s.best,s.progress=d,ctx.now end
    if ctx.now<(s.backoff or 0) then return false end
    if Bot.pilot.casting() then
        Bot.status="Glory opener: Cyclone through nearby pack / setup cast"
        return true
    end
    if d<=target.near+2 then
        if not s.stopped then Move.stop_moving();s.stopped=true end
        Bot.status="Glory opener: close contact"
        return true
    end
    s.stopped=false
    if ctx.now-s.progress>5000 then
        -- Permit the existing path recovery to work; no infinite target lock.
        s.backoff,s.progress,s.best=ctx.now+1800,ctx.now,d
        core.log("Bot: Glory opener approach stalled, allowing route recovery")
        return false
    end
    local result=Move.to(ctx,target,"sand_opener:"..tostring(target.id),{near=target.near,no_sprint=true})
    if result=="fail" then
        s.backoff=ctx.now+1500
        return false
    end
    Bot.status="Glory opener: approaching nearest combat target"
    return true
end

local function map_tick(ctx)
    if not Bot.map or Bot.map_new then
        Bot.map_new = false
        if Bot.map and not Bot.map.finished and ctx.area:get_id() ~= Bot.map.id and sub_area(ctx.area) then
            Bot.map.sub = ctx.area:get_id()
            Bot.event("entered " .. tostring(ctx.area:get_name() or Bot.map.sub) .. " (part of " .. tostring(Bot.map.name) .. ")")
        elseif Bot.map and Bot.map.sub and Bot.map.id == ctx.area:get_id() then
            Bot.map.sub = nil
            Bot.event("back in " .. tostring(Bot.map.name))
        elseif Bot.map and Bot.map.resume and Bot.map.id == ctx.area:get_id() and (not Bot.map.instance or Bot.map.instance==ctx.area:get_instance_id()) then
            Bot.map.resume = false
            reopen_blocked_tasks(Bot.map.route_recovery)
            Bot.map.route_recovery,Bot.map.route_block=nil,nil
            Bot.map.started = Bot.map.started + math.max(0, ctx.now - (Bot.map.left_at or ctx.now))
            Bot.map.left_at, Bot.map.exit_started = nil,nil
            Bot.event("back in " .. tostring(Bot.map.name))
        elseif Bot.map and Bot.map.instance and Bot.map.instance==ctx.area:get_instance_id() then
            -- Checkpoint travel/relog can reload the identical server instance.
            -- Never grant another time limit or reset its deaths/exit counters.
            Bot.event("same map instance re-entered; preserving timer and counters")
        else
            if Bot.map and not Bot.map.finished then finish_map("left the map") end
            start_map(ctx.area, ctx.now)
        end
    end
    update_ignore(ctx.now)
    pcall(Move.update_door_links, ctx)
    if not ctx.dodged and dodge(ctx) then return end
    if recover_blocked_route(ctx) then return end
    if unstuck(ctx) then return end
    local reason = want_exit(ctx)
    if not Bot.running then return end
    if reason and Bot.by_id.device and Bot.by_id.device.hold_exit and Bot.by_id.device.hold_exit(reason) then
        reason = nil
        Bot.status = "Map is done, waiting for manual exit"
    end
    local ph = Bot.by_id.playerhideout
    if reason and ph and Bot.enabled(ph) and ph.hold_exit(ctx, reason) then reason = nil end
    if not reason and sand_opening_move(ctx) then return end
    Objectives.update(ctx, Bot.map, Store.module("device").strategy)
    local loot_waiting, boss_loot_waiting = false,false
    ctx.revisit_deferred=reason=="map done"
    local list = Tasks.collect(Bot.modules, ctx)
    if reason=="map done" and Tasks.first_deferred_at and ctx.now<Tasks.first_deferred_at then
        reason=nil -- give the first deferred objective a bounded return chance
    end
    for _, t in ipairs(list) do
        if not Tasks.blacklist[t.key] and not Tasks.done[t.key] and t.module.id ~= "clear" and (t.collect or t.module.id == "loot" or (t.score or 0) > 2) then
            loot_waiting=true
            if t.kind=="bossloot" then boss_loot_waiting=true end
        end
    end
    if loot_waiting then
        Bot.map.waiting_at = ctx.now
    elseif reason == "map done" and Bot.map.waiting_at and ctx.now - Bot.map.waiting_at < 2500 then
        reason = nil
    end
    local hostile = reason ~= nil and reason ~= "too many deaths" and reason ~= "time limit (emergency)" and (enemies_near(CLEAR_BEFORE_PORTAL) > 0 or ritual_running())
    if reason and not hostile and not (loot_waiting and reason == "map done") and not (boss_loot_waiting and reason=="time limit") then
        exit_map(ctx, reason)
        return
    end
    local task = Tasks.choose(list,ctx)
    if task then Bot.map.idle_since = nil end
    if not task then
        if reason then exit_map(ctx, reason) return end
        Bot.map.idle_since = Bot.map.idle_since or ctx.now
        Bot.status = "nothing to do"
        if Bot.story_on() then
            if ctx.now - Bot.map.idle_since > STORY_RETRY_MS and Bot.by_id.story.retry(ctx) then Bot.map.idle_since = nil end
            return
        end
        local done = goals(ctx)
        if not done and Bot.by_id.clear and not Bot.map.dumped then
            Bot.map.dumped = true
            local ok, text = pcall(Bot.by_id.clear.debug, ctx)
            local path, why = core.storage.export_file("bot_nothing_to_do.txt", ok and text or tostring(text))
            core.log("Bot: nothing to do, state follows (" .. tostring(path or why) .. ")")
            for line in string.gmatch((ok and text or tostring(text)) .. "\n", "([^\n]*)\n") do core.log("Bot state: " .. line) end
        end
        if not done and Bot.by_id.clear and Bot.by_id.clear.frontier_pending(ctx.now) then
            Bot.status = "waiting for the map graph"
            return
        end
        if not done and ctx.now - Bot.map.started > 15000 and ctx.now - Bot.map.idle_since > 2500 then
            local m = Bot.map
            local boss_open = tostring(ctx.area:get_id()):find("ExpeditionSubArea_", 1, true) == 1 and ctx.now - m.started < 600000
            if (boss_open or (m.retries or 0) < 3) and (not m.retry_at or ctx.now - m.retry_at > 15000) then
                m.retries = (m.retries or 0) + 1
                m.retry_at = ctx.now
                Bot.door_search = true
                for key in pairs(Tasks.blacklist) do
                    if tostring(key):find("^explore:") or key == "boss_spot" then Tasks.blacklist[key] = nil end
                end
                Tasks.reopen()
                Tasks.failed = {}
                Move.reset()
                Bot.event("no way on, looking for doors and retrying (" .. m.retries .. (boss_open and ", boss still alive)" or "/3)"))
            end
            if not boss_open and (m.retries or 0)>=2 and ctx.now-m.idle_since>=18000
                and not m.route_idle_attempted and not m.route_recovery then
                m.route_idle_attempted=true
                local w=m.route_block or {}
                m.route_recovery={x=ctx.pos.x,y=ctx.pos.y,at=ctx.now,phase="checkpoint",tiles=w.tiles,keys=w.keys}
                Bot.event("no remaining reachable objectives: checking checkpoint or portal re-entry")
                return
            end
            if m.retry_at and ctx.now - m.retry_at < 15000 then
                Bot.status = "looking for a way on (doors, stairs)"
                return
            end
            exit_map(ctx, "nothing left")
        end
        return
    end
    if Tasks.observe(task,ctx) then
        Move.stop_moving()
        Tasks.defer(task,ctx,"15s without objective progress")
        Bot.essence_focus=nil
        Bot.idle_watch_state=nil
        Bot.status="Deferred stalled objective; clearing elsewhere"
        return
    end
    if task.entity_id then
        local e=core.object_manager.get_entity(task.entity_id)
        local essence=task.module and task.module.id=="essence"
        if e and not Act.rush_target(ctx,e,task.key) and Act.needs_zone(e,essence) then
            local p=Act.position(e)
            if p and Move.dist(ctx.pos,p)<=Act.zone_radius(ctx)+18 then
                local safe,note,timeout=Act.clear_zone(ctx,e,task.key)
                if not safe then
                    if timeout then
                        if Tasks.can_defer(task,ctx) then Tasks.defer(task,ctx,note)
                        else task.once=true;Tasks.finish(task,"fail",note) end
                    end
                    Bot.status=task.label..": "..note
                    return
                end
            end
        end
    end
    local st, note = Tasks.run(task, ctx)
    route_blocked(ctx,task,st,note)
    if st=="defer" then
        Move.stop_moving()
        Bot.essence_focus=nil
        Bot.idle_watch_state=nil
    end
    Bot.status = task.label .. (note and (": " .. note) or "") .. (st and (" [" .. st .. "]") or "")
end

local visit = { done = {}, area = nil }

local function story_town(ctx)
    local list = Tasks.collect({ Bot.by_id.story, Bot.by_id.waypoints, Bot.by_id.doors, Bot.by_id.clear }, ctx)
    local task = Tasks.choose(list,ctx)
    if not task then
        Bot.status = "looking around in " .. tostring(ctx.area:get_name())
        return
    end
    local st, note = Tasks.run(task, ctx)
    Bot.status = task.label .. (note and (": " .. note) or "") .. (st and (" [" .. st .. "]") or "")
end

local function town_module(ctx, m)
    if m.scope ~= "town" or not Bot.enabled(m) or visit.done[m.id] then return false end
    if not Bot.story_on() then return true end
    if not STORY_TOWN[m.id] then return false end
    if m.id ~= "well" and m.id ~= "questitems" and not visit.sorting then
        visit.sorting = Bot.by_id.story.bag_low()
        if not visit.sorting then return false end
    end
    visit.since = visit.since or {}
    visit.since[m.id] = visit.since[m.id] or ctx.now
    if ctx.now - visit.since[m.id] > STORY_TOWN_MS then
        visit.done[m.id] = true
        Bot.event(m.name .. " took too long, going on")
        return false
    end
    return true
end

local function town_tick(ctx)
    if visit.area ~= ctx.area:get_id() then
        visit = { done = {}, area = ctx.area:get_id(), arrived = ctx.now }
        Move.reset()
        if Bot.map and Bot.map.resume and not Bot.map.finished then
            Bot.map.left_at = Bot.map.left_at or ctx.now
        else
            if Bot.map and not Bot.map.finished then finish_map("left the map") end
            Bot.map = nil
        end
        if Bot.map then
            Bot.event("town run during " .. tostring(Bot.map.name))
        elseif Bot.stop_after_map then
            Bot.stop("scheduled stop")
            return
        elseif Stats.break_due(ctx.cfg, ctx.now) then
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
        if town_module(ctx, m) then
            local need, why = true, nil
            if m.need then need, why = m.need(ctx) end
            if not need then
                visit.done[m.id] = true
            else
                Trace.log("town " .. tostring(m.id))
                local ok, st, note = pcall(m.run, ctx)
                if not ok then
                    log_once("town " .. m.id, "Bot: " .. m.id .. " error: " .. tostring(st))
                    visit.done[m.id] = true
                    Bot.event(m.name .. " failed: " .. tostring(st))
                elseif st == "done" or st == "fail" then
                    visit.done[m.id] = true
                    if st == "fail" then Bot.event(m.name .. ": " .. tostring(note)) end
                    if m.id == "device" and st == "fail" then
                        local msg=tostring(note or "")
                        local shortage=msg:find("cannot craft a waystone, needed:",1,true)
                            or (msg:find("waystone spec not met:",1,true) and msg:find("; needed ",1,true))
                        local ex=Bot.by_id.exchange
                        if shortage and not visit.craft_restock_tried and ex and ex.request_map_restock and ex.request_map_restock(ctx) then
                            visit.craft_restock_tried=true
                            visit.done.exchange=nil
                            visit.done.device=nil
                            m.retry_craft_after_exchange()
                            Bot.event("waystone currency shortage: restocking before retry")
                        else
                            Bot.stop(msg)
                        end
                    end
                else
                    Bot.status = m.name .. (note and (": " .. note) or "")
                end
                return
            end
        end
    end
    if Bot.story_on() then return story_town(ctx) end
    Bot.status = "waiting in " .. ctx.area:get_name()
end

local HUB_PORTAL_MS = 8000

local function hub_tick(ctx)
    if visit.area ~= ctx.area:get_id() then
        visit = { done = {}, area = ctx.area:get_id(), arrived = ctx.now }
        Move.reset()
        Bot.event("this is the Breach monastery, not a map, going back to the hideout")
    end
    Bot.phase = "town"
    Bot.status = "leaving the monastery"
    if ctx.now - visit.arrived > 30000 then
        Bot.stop("Monastery exit stalled; manual quest interaction required")
        return
    end
    if ctx.now - visit.arrived > HUB_PORTAL_MS then
        for _, e in ipairs(core.object_manager.get_entities({ kind = "portal", max_distance = 150 }) or {}) do
            if e:is_targetable() == true then
                Act.interact(ctx, e, "hub_portal", { retry_ms = 1500, force = true })
                Bot.status = "leaving the monastery through the portal"
                return
            end
        end
    end
    if Act.every("hub_leave", 4000, ctx.now) then
        local ok, why = core.chat.command("hideout", nil, { direct = true })
        if not ok then log_once("hub_leave", "Bot: /hideout refused: " .. tostring(why)) end
    end
end

Bot.hub_tick = hub_tick

function Bot.start()
    if Bot.running then return end
    Bot.idle_reset()
    Bot.loot_wait_until, Bot.loot_waiting, Bot.loot_confirmed = nil, nil, nil
    Trace.arm(0)
    configure_evade()
    Bot.running = true
    Bot.stop_after_map = false
    Bot.phase = "idle"
    Bot.session = { started = core.get_update_time(), maps = 0, deaths = 0, loot = 0, value = 0, value_ex = 0 }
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

local LOGIN_TRIES, LOGIN_RETRY_MS, LOGIN_SETTLE_MS = 3, 20000, 5000
local login = { since = nil, at = -math.huge, tries = 0 }

local function poll_login(now)
    local stage = core.get_stage()
    if stage == core.stage.IN_GAME then login.tries = 0 end
    if stage ~= core.stage.LOGIN then
        login.since = nil
        return false
    end
    Bot.relogging = nil
    if Store.cfg().movement.auto_login == false then
        Bot.stop("disconnected, automatic login is off")
        return true
    end
    if not login.since then
        login.since = now
        Bot.event("disconnected, at the login screen")
    end
    if now - login.since < LOGIN_SETTLE_MS then
        Bot.status = "logging in again"
        return true
    end
    if login.tries > 0 and now - login.at < LOGIN_RETRY_MS then
        Bot.status = "logging in again (try " .. login.tries .. ")"
        return true
    end
    if login.tries >= LOGIN_TRIES then
        Bot.stop("could not log in again after " .. LOGIN_TRIES .. " tries")
        return true
    end
    if not Act.every("login_key", 1000, now) then return true end
    local ok, why = core.input.press_key(0x0D)
    if ok then
        login.tries = login.tries + 1
        login.at = now
        core.log("Bot: login try " .. login.tries .. " sent")
        Bot.status = "logging in again (try " .. login.tries .. ")"
    else
        Bot.status = "cannot log in again: " .. tostring(why) .. (why == "not_focused" and " (bring the game window to the front)" or "")
    end
    return true
end

local MANUAL_STOPS = { hotkey = true, harness = true, ["scheduled stop"] = true, ["idle watchdog"] = true }

function Bot.stop(reason)
    if not Bot.running then return end
    Bot.idle_reset()
    Bot.loot_wait_until, Bot.loot_waiting, Bot.loot_confirmed = nil, nil, nil
    Act.reset_loot()
    if MANUAL_STOPS[reason] and Store.cfg().movement.continuous then
        Store.cfg().movement.continuous = false
        Store.touch()
    end
    Bot.running = false
    Bot.stopped_at = core.get_update_time()
    Bot.phase = "idle"
    Bot.status = "stopped: " .. tostring(reason)
    Move.release_all()
    Act.release_due(math.huge)
    Move.reset()
    if Patterns then pcall(Patterns.clear) end
    pcall(Dangers.clear)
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

-- Runs ahead of the combat/navigation early returns. A failed map is owned
-- by recovery until a DIFFERENT server instance or town is actually observed.
function Bot.exit_recovery_tick(ctx)
    local g=Bot.exit_guard_get()
    if not g or ctx.me:get_name()~=g.name then return false end
    local inst=ctx.area:get_instance_id()
    if ctx.area:is_hideout() or ctx.area:is_town() or (inst and inst~=g.instance) then
        Bot.exit_guard_save(nil)
        Bot.exit_guard_runtime=nil
        if Bot.map then Bot.map.resume=false end
        Bot.event("failed map recovery: exited instance; continuing normally")
        return false
    end
    if not inst then return false end
    if Bot.story_on() then return false end
    if g.phase=="blocked" then
        Bot.stop("failed map: all exit routes exhausted, manual exit required")
        return true
    end
    if g.phase=="expiry" then
        if os.time()<(g.wait_until or 0) then
            Bot.relogging={at=ctx.now,name=g.name,map_exit=true,hold_until=g.wait_until}
            return true
        end
        g.phase="final";g.escape_at=nil
    elseif g.phase=="relog" then
        g.phase="escape"
        Bot.event("failed map: same instance "..tostring(inst).." after relog; trying alternate exits immediately")
    end
    if not g.escape_at then g.escape_at=os.time(); Bot.exit_guard_save(g) end
    Bot.phase="map"
    if Bot.map then Bot.map.resume=false end
    local elapsed=os.time()-g.escape_at
    local r=Bot.exit_guard_runtime
    if not r or r.instance~=inst or r.phase~=g.phase then
        r={instance=inst,phase=g.phase};Bot.exit_guard_runtime=r
        Move.release_all();Move.reset();Act.close_panels(ctx.now)
    end
    if elapsed>=65 then
        Move.release_all();Move.reset(); Act.close_panels(ctx.now)
        if g.phase=="final" then
            g.phase="blocked";Bot.exit_guard_save(g)
            Bot.stop("failed map: still in same instance after expiry wait; manual exit required")
        else
            -- StartGame cannot request a new map instance. Let the empty
            -- server instance expire once rather than keeping it alive by relogging.
            g.phase="expiry";g.wait_until=os.time()+20*60;Bot.exit_guard_save(g)
            Bot.relogging={at=ctx.now,name=g.name,map_exit=true,hold_until=g.wait_until}
            Bot.event("failed map: alternate exits exhausted; logging out for one 20-minute instance expiry wait")
        end
        return true
    end
    -- Do not drag the player into hazards while trying to leave, but the
    -- wall-clock deadline above still advances even when dodging.
    if dodge(ctx) then return true end
    if Bot.pilot.interrupt_channel then Bot.pilot.interrupt_channel("failed map exit") end
    local portal=Act.own_portal(ctx.me,180)
    if portal and portal:is_targetable()==true and (elapsed<15 or elapsed>=45) then
        Act.interact(ctx,portal,"failed_map_portal",{retry_ms=1200,force=true})
        Bot.status="failed map: taking own return portal"
        return true
    end
    if elapsed<15 or elapsed>=45 then
        if Act.every("failed_map_hideout",8000,ctx.now) then
            local ok,why=core.chat.command("hideout",nil,{direct=true})
            core.log("Bot: failed map /hideout -> "..tostring(ok).." "..tostring(why))
        end
        if stat(ctx.me,"disable_player_portals")<1 then Act.open_portal(ctx.now,ctx.cfg.movement.portal_key) end
        for _,e in ipairs(core.object_manager.get_entities({has_type="area_transition",max_distance=180}) or {}) do
            local dest=e:get_target_area()
            if type(dest)=="string" and dest:lower():find("hideout",1,true) and e:is_targetable()==true then
                Act.interact(ctx,e,"failed_map_exit:"..tostring(e:get_id()),{retry_ms=1200,force=true})
                break
            end
        end
        Bot.status="failed map: attempting return portal or hideout exit"
        return true
    end
    -- Move out of the sealed arena via a known non-boss checkpoint, then
    -- try the portal again from its position. Never guess an unknown ID.
    local nearest,nd,other,od=nil,math.huge,nil,math.huge
    for _,cp in ipairs(core.checkpoints.get_known() or {}) do
        if cp.id and not cp.is_boss then
            local d=Move.dist(ctx.pos,cp)
            if d<nd then nearest,nd=cp,d end
            if d>45 and d<od then other,od=cp,d end
        end
    end
    if other and not r.travelled and core.checkpoints.is_panel_open()==true then
        Bot.wall_panel_until=ctx.now+3000
        if Act.every("failed_map_checkpoint_travel",1500,ctx.now) then
            local ok,why=core.checkpoints.travel(other.id,{require_panel=true})
            if ok and ok.sent~=false then r.travelled=true end
            core.log("Bot: failed map checkpoint travel -> "..tostring(ok).." "..tostring(why))
        end
    elseif nearest and not r.travelled then
        if nd>12 then
            Move.to(ctx,{x=nearest.x,y=nearest.y},"failed_map_checkpoint:"..tostring(nearest.id),{near=8,urgent=true})
        else
            for _,e in ipairs(core.object_manager.get_entities({has_type="checkpoint",max_distance=25}) or {}) do
                if e:is_targetable()==true then
                    Bot.wall_panel_until=ctx.now+3000
                    Act.interact(ctx,e,"failed_map_checkpoint_open",{force=true,retry_ms=1500})
                    break
                end
            end
            if not other then r.travelled=true end
        end
    else r.travelled=true end
    if r.travelled then
        Act.close_panels(ctx.now)
        if stat(ctx.me,"disable_player_portals")<1 then Act.open_portal(ctx.now,ctx.cfg.movement.portal_key) end
    end
    Bot.status="failed map: alternate checkpoint exit"
    return true
end

function Bot.tick(now)
    log_status(now)
    Store.flush()
    Move.mouse_fallback = Store.cfg().movement.mouse_fallback == true
    Move.avoid_danger = Store.cfg().evade.enabled == true
    Move.poll_tracked()
    Move.poll_sprint(now)
    Act.release_due(now)
    if Bot.release_dodge then
        Bot.release_dodge = false
        core.movement.set_dodge_roll_state(false)
    end
    if not Bot.running then return end
    local recovery=Bot.exit_guard_get()
    if recovery and recovery.phase=="expiry" and (core.get_stage()==core.stage.CHARACTER_SELECT or core.get_stage()==core.stage.LOGIN) then
        if os.time()<(recovery.wait_until or 0) then
            if not Bot.relogging then Bot.relogging={at=now,name=recovery.name,map_exit=true,hold_until=recovery.wait_until} end
            if poll_relog(now) then return end
        end
    end
    if poll_login(now) then return end
    if not Bot.relogging and core.get_stage() == core.stage.CHARACTER_SELECT and not Bot.relog_failed then
        local okN, name = pcall(core.storage.get, "bot_char")
        Bot.relogging = { at = now, why = "character selection", name = okN and type(name) == "string" and name or nil }
        Bot.event("relogging: at the character selection")
    end
    if poll_relog(now) then return end
    local input = core.input.get_state()
    if not input.game_focused and not Store.cfg().movement.background then
        Bot.idle_reset()
        Bot.status = "paused: game not in focus"
        return
    end
    if input.paused then
        Bot.idle_reset()
        Bot.status = "paused: panic key"
        return
    end
    if not input.game_paused then Bot.paused_since = nil end
    if input.game_paused then Bot.paused_since = Bot.paused_since or now end
    local ph = Bot.by_id.playerhideout
    local story = Bot.story_on() and Bot.by_id.story
    local shopping = input.game_paused and now - Bot.paused_since < 40000
        and (now < (Bot.wall_panel_until or 0) or core.game_ui.is_open("favours") == true or (ph ~= nil and ph.selecting()) or (story and (story.selecting() or core.game_ui.is_open("reward") == true)))
    if story and input.game_paused and not shopping and now - Bot.paused_since < PLAYER_PANEL_MS then
        for _, panel in ipairs(PLAYER_PANELS) do
            if core.game_ui.is_open(panel) == true then
                Bot.status = "waiting: you have a window open"
                return
            end
        end
    end
    if input.game_paused and not shopping then
        Bot.idle_reset()
        if core.game_ui.is_open("expedition_remnant") == true then
            if Act.every("close_remnant", 500, now) then core.game_ui.close("expedition_remnant", { queued = true }) end
            Bot.status = "closing the rune window"
            return
        end
        local here = core.object_manager.get_current_area()
        if here and here:is_town() ~= true and here:is_hideout() ~= true then
            for _, panel in ipairs({ "world_map", "atlas", "endgame_atlas" }) do
                if core.game_ui.is_open(panel) == true then
                    if Act.every("close_world_panel", 1500, now) then
                        local r, why = core.game_ui.close_panels()
                        core.log("Bot: " .. panel .. " is open in the map and pauses the game, closing it: " .. tostring(r and r.closed or why))
                    end
                    Bot.status = "closing the world map"
                    return
                end
            end
        end
        if here and here:is_town() ~= true and here:is_hideout() ~= true and now - Bot.paused_since > 20000 then
            if Act.every("close_paused_panels", 5000, now) then
                local r, why = core.game_ui.close_panels()
                core.log("Bot: the game is paused for over 20 s, closing the open windows: " .. tostring(r and table.concat(r.shown or {}, ", ") or why))
            end
        end
        Bot.status = "waiting: game paused"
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
        if Act.every("resurrect", 2000, now) then
            local okR, r, why = pcall(core.combat.respawn, "checkpoint")
            if not (okR and r) then
                log_once("respawn", "Bot: respawn refused: " .. tostring(okR and why or r))
                core.game_ui.resurrect("checkpoint")
            end
        end
        return
    end
    local ctx = make_ctx(now, me, area)
    if not ctx.pos then return end
    if Bot.exit_recovery_tick(ctx) then return end
    Bot.interaction_guard_id=nil
    if Bot.phase == "map" then
        local ok, err = pcall(require("bot.crystals").update, ctx.now, ctx.pos)
        if not ok then log_once("encounter scan", "Bot: essence scan error: " .. tostring(err)) end
        Bot.essence_focus=nil
        local module=Bot.by_id.essence
        if ok and module and Bot.allows(module) then
            Bot.essence_focus=require("bot.crystals").nearby(ctx.pos,65,function(c)
                local key="essence:"..tostring(c.id)
                return not Tasks.done[key] and not Tasks.blacklist[key]
                    and (not Tasks.waiting[key] or now>=Tasks.waiting[key])
                    and not Tasks.is_deferred(key,now)
            end)
        end
        if Bot.essence_focus and Act.rush_interactions(ctx) then
            -- Keep the interaction focus without scanning or clearing the pack.
            -- Released monsters remain targetable by the existing combat rotation.
            Bot.essence_zone_cache=nil
            local cur=Tasks.current
            if Move.dist(ctx.pos,Bot.essence_focus)>25 or (cur and (tostring(cur.key):find("^ritual_active:") or tostring(cur.key):find("^ritual_return:"))) then
                Bot.essence_focus=nil
            end
        elseif Bot.essence_focus then
            local focus=Bot.essence_focus
            local cached=Bot.essence_zone_cache
            if not cached or cached.id~=focus.id or now-cached.at>=120 then
                local clear=Act.zone_check(ctx,focus)
                cached={id=focus.id,at=now,clear=clear};Bot.essence_zone_cache=cached
            end
            if cached.clear then Bot.encounter_pause(now,500) else Bot.essence_focus=nil end
        end
    end
    local okF, in_fog = pcall(deadly_fog, ctx)
    if not okF then log_once("deadly fog", "Bot: fog check error: " .. tostring(in_fog)) end
    if okF and in_fog then return end
    if Bot.phase=="map" and Bot.map and Bot.map.start_death_exit and not Bot.map_new and not Bot.story_on() then
        exit_map(ctx,"too many deaths")
        return
    end
    if Bot.phase == "map" and Bot.story_on() then
        local okS, hiding, note = pcall(Bot.by_id.story.shelter, ctx)
        if not okS then log_once("story shelter", "Bot: shield check error: " .. tostring(hiding)) end
        if okS and hiding then
            Bot.status = note
            return
        end
    end
    if Bot.phase == "map" then
        survive.sense(ctx)
        local until_at, confirmed = Act.poll_loot(now, ctx.pos)
        Bot.loot_wait_until = until_at
        if now < until_at then
            Bot.idle_watch_state = nil
            if not Bot.loot_waiting then
                Move.sprint_stop("container loot")
                Move.stop_moving()
                Bot.loot_waiting = true
                Bot.loot_origin = { x=ctx.pos.x, y=ctx.pos.y }
            end
            Bot.loot_confirmed = confirmed
        else
            Bot.loot_waiting, Bot.loot_confirmed, Bot.loot_origin = nil, nil, nil
            if Bot.idle_watch(ctx) then return end
        end
        if Bot.dodge_first(ctx) then return end
    end
    if Bot.phase == "map" and Bot.survive_watch(ctx) then return end
    if Bot.phase == "map" and now < (Bot.loot_wait_until or 0) then
        -- Combat and emergency dodges are still allowed; exploration, new
        -- interactions and map exits wait until the drops have settled.
        Bot.status = Bot.loot_confirmed and string.format("Waiting for container loot (%.1fs)", (Bot.loot_wait_until-now)/1000)
            or "Waiting for container to open"
        return
    end
    if Bot.phase == "map" and Bot.engage_watch(ctx) then return end
    for _, m in ipairs(Bot.modules) do
        if m.takeover and Bot.enabled(m) and (m.id == "story") == Bot.story_on() then
            local okT, stT, noteT = pcall(m.takeover, ctx)
            if not Bot.running then return end
            if not okT then
                log_once("takeover " .. m.id, "Bot: " .. m.id .. " error: " .. tostring(stT))
            elseif stT then
                Bot.status = m.name .. (noteT and (": " .. noteT) or "")
                return
            end
        end
    end
    local kind = area_kind(area)
    if kind == "map" then
        Bot.phase = "map"
        map_tick(ctx)
    elseif kind == "hub" then
        hub_tick(ctx)
    else
        town_tick(ctx)
    end
end

function Bot.area_change(area)
    Bot.essence_focus=nil
    Bot.interaction_guard_id, Bot.essence_zone_cache=nil,nil
    Move.sprint_stop("area changed")
    Bot.encounter_wait_until = nil
    Bot.loot_wait_until, Bot.loot_waiting, Bot.loot_confirmed = nil, nil, nil
    Act.reset_loot()
    Bot.idle_reset()
    evading = { cell=nil, until_at=0, wait_until=0, boss_at=-math.huge, logged=-math.huge, starts={}, calm_until=-math.huge }
    Bot.dodge_until, Bot.dodge_must, Bot.hold_combat_until = nil, nil, nil
    Bot.holding_still = false
    Move.crossing_area_changed(area)
    Circle.reset()
    Immune.on_area()
    local keep = Bot.map and Bot.map.resume and area and (area_kind(area) ~= "map" or area:get_id() == Bot.map.id)
    local sub_switch = Bot.map and not Bot.map.finished and area and area_kind(area) == "map" and (sub_area(area) or (Bot.map.sub and area:get_id() == Bot.map.id))
    Bot.map_new = true
    Bot.door_search = false
    visit = { done = {}, area = nil }
    exit_state = { bad = {}, sealed_since = nil, blocked_since = nil }
    unwalk.since = nil
    Bot.unwalk_since = nil
    Trace.log("area tasks reset")
    if keep then
        Tasks.current = nil
        Tasks.proposals = {}
        Tasks.reset_costs()
    else
        Tasks.reset()
        ignore = { seen = {}, ignored = {} }
    end
    Trace.log("area move reset")
    Move.reset(true)
    for _, m in ipairs(Bot.modules) do
        if m.on_area and not (keep and not sub_switch and m.keep_on_resume) then
            Trace.log("area " .. tostring(m.id))
            pcall(m.on_area, area)
        end
    end
    Trace.log("area done")
end

function Bot.on_death()
    if not Bot.running then return end
    Bot.loot_wait_until, Bot.loot_waiting, Bot.loot_confirmed = nil, nil, nil
    Act.reset_loot()
    Bot.session.deaths = Bot.session.deaths + 1
    local now = core.get_update_time()
    local recent = {}
    for _, at in ipairs(Bot.session.recent_deaths or {}) do
        if now - at <= 600000 then recent[#recent + 1] = at end
    end
    recent[#recent + 1] = now
    Bot.session.recent_deaths = recent
    if Bot.map then
        Bot.map.deaths = Bot.map.deaths + 1
        if not Bot.story_on() and now-(Bot.map.started or now)<90000 then
            Bot.map.start_deaths=(Bot.map.start_deaths or 0)+1
            if Bot.map.start_deaths>=2 then
                Bot.map.start_death_exit=true
                Bot.event("two deaths in the first 90 seconds; abandoning this map, continuing mapping")
            end
        end
    end
    Stats.add_death()
    Bot.event("died")
    pcall(survive.report)
    -- Keep the session running across deaths. The existing per-map death
    -- limit handles leaving a failed map without stopping the bot.
    if #recent == 3 then
        Bot.event("three deaths within ten minutes; continuing mapping")
    end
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
    if Bot.phase == "map" and not Bot.story_on() then Move.crossed(at) end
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

function Bot.note_loot(item)
    for _, total in ipairs({ Bot.session, Bot.map }) do
        total.loot += 1
        total.value += item.value
        total.value_ex += item.value_ex
    end
    local breach = Bot.map.breach
    if breach and tostring(item.name):find("Wombgift", 1, true) then breach.wombgifts += item.stack end
    table.insert(Bot.pickups, 1, { name = item.name, stack = item.stack, value = item.value, value_ex = item.value_ex, visual_id = item.visual_id, at = os.time() })
    Bot.pickups[PICKUPS + 1] = nil
end

local remote = { seen = nil, at = -math.huge }
local AUTOSTART_MS = 15000
local RESTART_MS = 180000

local function keep_running(now)
    local stage = core.get_stage()
    local g=Bot.exit_guard_get()
    if g and g.phase=="blocked" then
        local area=core.object_manager.get_current_area()
        if not area or not area:get_instance_id() or area:get_instance_id()==g.instance then return end
    end
    local ready = stage == core.stage.IN_GAME or Bot.stopped_at ~= nil and (stage == core.stage.CHARACTER_SELECT or stage == core.stage.LOGIN)
    if Bot.running or not Store.cfg().movement.continuous or not ready then
        remote.idle_at = nil
        return
    end
    remote.idle_at = remote.idle_at or now
    if now - remote.idle_at < (Bot.stopped_at and RESTART_MS or AUTOSTART_MS) then return end
    remote.idle_at = nil
    Bot.relog_failed = nil
    login.tries = 0
    Bot.start()
    Bot.event("started by itself (continuous run)")
end

local wander = { rows = {}, at = -math.huge, logged = -math.huge }

local function wander_watch(now)
    if not Bot.running or Bot.phase ~= "map" then
        wander.rows = {}
        return
    end
    if now - wander.at < 1000 then return end
    wander.at = now
    local me = core.object_manager.get_local_player()
    local p = me and me:get_position()
    if not p then return end
    local rows = wander.rows
    rows[#rows + 1] = { x = p.x, y = p.y }
    if #rows > 45 then table.remove(rows, 1) end
    if #rows < 45 or now - wander.logged < 45000 then return end
    local walked, x1, x2, y1, y2 = 0, math.huge, -math.huge, math.huge, -math.huge
    for i, r in ipairs(rows) do
        if i > 1 then walked = walked + Move.dist(rows[i - 1], r) end
        x1, x2, y1, y2 = math.min(x1, r.x), math.max(x2, r.x), math.min(y1, r.y), math.max(y2, r.y)
    end
    local size = math.max(x2 - x1, y2 - y1)
    if size < 25 or (walked > size * 6 and size < 300) then
        wander.logged = now
        core.log(string.format("Bot: wandering check: walked %.0f cells in 45 s inside %.0f cells at %.0f,%.0f, status %s", walked, size, p.x, p.y, tostring(Bot.status)))
    end
end

function Bot.poll_remote(now)
    if now - remote.at < 500 then return end
    remote.at = now
    keep_running(now)
    if not remote.resumed then
        remote.resumed = true
        local okR, r = pcall(core.storage.get, "bot_resume")
        if okR and type(r) == "table" then
            pcall(core.storage.set, "bot_resume", nil)
            if os.time() - (tonumber(r.at) or 0) < 60 and not Bot.running then
                Bot.start()
                Bot.stop_after_map = r.stop_after == true
                Bot.event("resumed after a plugin reload")
            end
        end
    end
    local ok, cmd = pcall(core.get_setting, "lua.claude.bot_cmd")
    cmd = ok and type(cmd) == "string" and cmd or nil
    if cmd and cmd ~= remote.seen then
        local first = remote.seen == nil
        remote.seen = cmd
        if not first then
            local action = cmd:match("^(%a+)")
            if action == "start" then
                Bot.start()
                remote.arm = true
            elseif action == "run" then
                Store.cfg().movement.continuous = true
                Store.touch()
                Bot.start()
                remote.arm = false
                Bot.stop_after_map = false
            elseif action == "stop" then
                Bot.stop("harness")
            elseif action == "explan" then
                local okP, why = Bot.preview_expedition()
                core.log("Bot: expedition preview " .. (okP and "started" or tostring(why)))
            elseif action == "exscan" then
                local ex = Bot.by_id.exchange
                if ex and ex.scan_start then ex.scan_start() end
            elseif action == "devset" then
                local k, v = cmd:match("^%a+%s+([%w_%.]+)=(.-)|")
                if k then
                    local val = v
                    if v == "true" then val = true elseif v == "false" then val = false elseif tonumber(v) then val = tonumber(v) end
                    local id, key = k:match("^([%w_]+)%.([%w_]+)$")
                    local target = id == "evade" and Store.cfg().evade or Store.module(id or "device")
                    target[key or k] = val
                    Store.touch()
                    core.log("Bot: " .. (id or "device") .. " setting " .. (key or k) .. " = " .. tostring(val))
                end
            elseif action == "lootspot" then
                local x, y = cmd:match("^%a+%s+(%d+),(%d+)|")
                if x then
                    require("bot.modules.loot").add_spot(tonumber(x), tonumber(y))
                    core.log("Bot: going back for loot at " .. x .. "," .. y)
                end
            elseif action == "page" then
                Bot.ui_page = tonumber(cmd:match("^%a+%s+(%d+)|"))
            elseif action == "sprint" then
                local on = cmd:match("^%a+%s+(%a+)|") == "on"
                Store.cfg().evade.sprint_travel = on
                Store.touch()
                core.log("Bot: sprint travel " .. (on and "on" or "off"))
            elseif action == "mapfilter" then
                local arg = cmd:match("^%a+%s+(.-)|")
                if arg then
                    Store.module("device").map_filter = arg
                    Store.touch()
                    core.log("Bot: map filter set to " .. arg)
                end
            elseif action == "waytabs" then
                local arg = cmd:match("^%a+%s+(.-)|")
                if arg then
                    Store.module("device").waystone_tabs = arg
                    Store.touch()
                    core.log("Bot: waystone tabs set to " .. arg)
                end
            end
        end
    end
    local exm = Bot.by_id.exchange
    if exm and exm.scan_tick then exm.scan_tick() end
    pcall(wander_watch, now)
    if remote.arm and Bot.running and Bot.map and not Bot.map.finished then
        remote.arm = false
        Bot.stop_after_map = true
    end
    local t = Tasks.current
    local me = core.object_manager.get_local_player()
    local pos = me and me:get_position()
    local parts = {
        "pos=" .. (pos and (math.floor(pos.x) .. "," .. math.floor(pos.y)) or "-") .. " goal=" .. (t and t.cell and (math.floor(t.cell.x) .. "," .. math.floor(t.cell.y)) or "-") .. " path=" .. tostring(Move.status),
        "running=" .. tostring(Bot.running), "phase=" .. tostring(Bot.phase), "status=" .. tostring(Bot.status),
        "task=" .. (t and (tostring(t.module and t.module.id) .. ": " .. tostring(t.label)) or "-"),
        "note=" .. tostring(Tasks.note), "move=" .. tostring(Move.native_why),
    }
    for k, p in ipairs(Tasks.proposals or {}) do
        if k > 10 then break end
        parts[#parts + 1] = "p" .. k .. "=" .. tostring(p.module and p.module.id) .. ": " .. tostring(p.label) .. " (" .. string.format("%.2f", p.score or 0) .. ")"
    end
    for k, e in ipairs(Bot.events) do
        if k > 12 then break end
        parts[#parts + 1] = "e" .. k .. "=" .. os.date("%H:%M:%S", e.at) .. " " .. e.text
    end
    pcall(core.set_setting, "bot_status", table.concat(parts, string.char(10)))
end

return Bot
