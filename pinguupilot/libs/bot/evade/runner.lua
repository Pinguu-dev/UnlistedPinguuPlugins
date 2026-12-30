local Shim = require("bot.evade.shim")
local T = require("bot.evade.pattern_timing")

local R = { shapes = 0, active = 0, loaded = {}, threats = {} }

local GROUPS = {
    { file = "bot.evade.bosses", group = "Bosses", key = "boss_patterns" },
    { file = "bot.evade.effects", group = "Effects", key = "effect_patterns" },
    { file = "bot.evade.sanctum", group = "SanctumTraps", key = "sanctum_patterns" },
    { file = "bot.evade.ultimatum", group = "Ultimatum", key = "ultimatum_patterns" },
    { file = "bot.evade.voidfog", group = "AmanamusVoidFog", key = "void_fog" },
}

local modules = {}
for _, g in ipairs(GROUPS) do
    local ok, m = pcall(require, g.file)
    if ok then
        modules[g.group] = m
        R.loaded[#R.loaded + 1] = g.group
    else
        core.log_warning("Bot: evade patterns " .. g.group .. " failed to load: " .. tostring(m))
    end
end

local by_key = {}
R.patterns = 0
for ao, entry in pairs(Shim.registry) do
    by_key[ao:lower()] = entry
    R.patterns += 1
end
core.log("Bot: " .. R.patterns .. " evade patterns loaded (" .. table.concat(R.loaded, ", ") .. ")")

local HORIZON = 1.8
local RESYNC_MS = 2000
local UNHOOKED_MS = 100
local RETRY_MS = 100
local BARE_TRIES = 5
local REASON_MS = 3000
local STUDY_MS = 150
local SAVE_MS = 30000
local STORE_KEY = "evade_contacts"
local MOST = 200
local RANGE = 200
local PER_SCAN = 80
local KEEP_MS = 150
local BASELINE_MS = 200
local MIN_BASE_MS = 45
local CELL = 250 / 23
local HALF = 0.5
local BURST = 0.36
local STANDING_ENTER = 0.5

local OTHERS = { item = true, player = true, chest = true, npc = true }
local MOVING = {}
for _, name in ipairs({
    "spike_proj", "fire_skull_mortar", "sand_orb", "greater_fireball_proj", "lightning_cage_proj", "basic_proj", "sandmortar_proj",
    "head_fireball_proj", "waveProj", "sword_spin", "SnowballBase", "BulletHellProj", "SpiritOfTheOxStampede", "ExpeditionTornado",
    "PrecursorCentipedeTrainStart", "PrecursorCentipedeTrainMid", "PrecursorCentipedeTrainEnd", "sand_tornado", "mini_tornado",
    "VaalBall", "CircleVaalBall", "GreatWhiteOne_FinTracker", "LivingBlood", "lightningstorm_trackingbolt", "Revenant",
}) do MOVING[name:lower()] = true end

local ALWAYS = { dualstrike_01 = true, centipede_barage_01 = true, triangle_slam_01 = true, disco_lasers_01 = true }
local ALWAYS_WORDS = { "breath", "vomit", "flame", "claw_laser" }

local watched, waiting, skipped, known = {}, {}, {}, {}
local learn, order = {}, {}
local dirty, saved_at, studied_at = false, -math.huge, -math.huge
local area, synced, hooked, turn = nil, -math.huge, false, 0

do
    local ok, stored = pcall(core.storage.get, STORE_KEY)
    if ok and type(stored) == "table" and type(stored.order) == "table" and type(stored.clips) == "table" then
        for _, path in ipairs(stored.order) do
            if type(stored.clips[path]) == "table" then
                known[path] = stored.clips[path]
                order[#order + 1] = path
            end
        end
    end
end

local function save(now)
    if not dirty then return end
    dirty, saved_at = false, now
    local clips = {}
    for _, path in ipairs(order) do clips[path] = known[path] end
    pcall(core.storage.set, STORE_KEY, { order = order, clips = clips })
end

local function always(clip)
    if not clip then return true end
    if ALWAYS[clip] then return true end
    for _, w in ipairs(ALWAYS_WORDS) do
        if clip:find(w, 1, true) then return true end
    end
    return false
end

local function forget()
    watched, waiting, skipped, learn = {}, {}, {}, {}
    synced = -math.huge
end

function R.clear()
    save(core.get_update_time())
    forget()
    R.threats, R.shapes, R.active = {}, 0, 0
end

local function plain(e)
    local ok, p = pcall(e.get_path, e)
    return ok and p and (tostring(p):gsub("@.*$", "")) or nil
end

local function watch(e, id, now)
    local kind = e:get_kind()
    if OTHERS[kind] then
        skipped[id] = true
        return
    end
    local ok, ao, why = pcall(e.get_animated_path, e)
    local reason = not ok or why ~= nil
    ao = ok and ao and tostring(ao) or nil
    local path = nil
    local entry = ao and by_key[ao:lower()]
    if not entry then
        path = plain(e)
        entry = path and by_key[path:lower()]
        ao = entry and path or ao
    end
    if not ao then
        local w = waiting[id] or { e = e, bare = 0, first = now }
        if not reason then w.bare += 1 end
        w.at = now + RETRY_MS
        if w.bare < BARE_TRIES and now - w.first < REASON_MS then
            waiting[id] = w
        else
            waiting[id], skipped[id] = nil, true
        end
        return
    end
    waiting[id] = nil
    if not entry then
        skipped[id] = true
        return
    end
    local w = { e = e, ao = ao, fn = entry.fn, group = entry.group, monster = kind == "monster" }
    w.moving = MOVING[(ao:match("([^/]+)%.ao$") or ""):lower()] == true
    w.pet = ao:find("Metadata/Pet/", 1, true) ~= nil
    if w.monster then
        local okR, rarity = pcall(e.get_rarity, e)
        w.boss = okR and rarity == "unique"
        w.path = path or plain(e)
        if w.path and known[w.path] == nil then learn[w.path] = true end
    end
    watched[id] = w
end

function R.added(e)
    hooked = true
    local id = e:get_id()
    if id and not watched[id] then
        skipped[id] = nil
        watch(e, id, core.get_update_time())
    end
end

function R.removed(id)
    watched[id], waiting[id], skipped[id] = nil, nil, nil
end

local function resync(now)
    synced = now
    local left, seen = PER_SCAN, {}
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = RANGE }) or {}) do
        local id = e:get_id()
        if id then
            if skipped[id] then
                seen[id] = true
            elseif not watched[id] and not waiting[id] then
                watch(e, id, now)
                if skipped[id] then seen[id] = true end
                left -= 1
                if left == 0 then
                    synced = -math.huge
                    return
                end
            end
        end
    end
    skipped = seen
end

local function contacts_in(clip)
    local out = {}
    for _, m in ipairs(clip.melee_damage_patterns or {}) do
        local first = m.key_frames and m.key_frames[1]
        if first and first.fraction then out[#out + 1] = first.fraction end
    end
    local length = (clip.effective_duration_ms or 0) / 1000
    if #out == 0 and length > 0 then
        for _, at in ipairs(clip.contact_times_s or {}) do
            if at > 0.05 then out[#out + 1] = at / length end
        end
    end
    if #out == 0 then return nil end
    table.sort(out)
    local slim = {}
    for _, f in ipairs(out) do
        if #slim == 0 or f - slim[#slim] > 0.03 then slim[#slim + 1] = math.round(f * 1000) / 1000 end
    end
    return slim
end

local function pressed()
    for _, h in ipairs(R.threats) do
        if not h.noroll then return true end
    end
    return false
end

local function study(now)
    if dirty and now - saved_at >= SAVE_MS then save(now) end
    if R.idle == false or now - studied_at < STUDY_MS or not next(learn) or pressed() then return end
    local path = next(learn)
    learn[path], studied_at = nil, now
    local clips = {}
    known[path] = clips
    if not core.data.get_asset_telegraphs then return end
    local ok, t = pcall(core.data.get_asset_telegraphs, path)
    if not ok or type(t) ~= "table" then return end
    for _, clip in pairs(t.clips or {}) do
        local name = tostring(clip.name or clip.base_animation or "")
        if name ~= "" and not clips[name] then clips[name] = contacts_in(clip) end
    end
    order[#order + 1] = path
    if #order > MOST then known[table.remove(order, 1)] = nil end
    dirty = true
end

local function against_us(w)
    if w.pet then return w.e:is_hostile() == true end
    if w.monster then return w.e:is_hostile() ~= false end
    local ok, mine = pcall(w.e.is_owned_by_player, w.e)
    return not ok or mine ~= true
end

local function spot(e, actor)
    local ok, p = pcall(e.get_world_position, e)
    if ok and type(p) == "table" and p.x then return p.x / CELL, p.y / CELL end
    local q = actor:getLocation()
    return q.X + HALF, q.Y + HALF
end

local function track(w, x, y, now)
    local trail = w.trail or {}
    w.trail = trail
    trail[#trail + 1] = { x = x, y = y, at = now }
    while #trail > 2 and now - trail[2].at >= BASELINE_MS do table.remove(trail, 1) end
    local old = trail[1]
    local dt = now - old.at
    if dt < MIN_BASE_MS then return nil end
    return (x - old.x) / dt * 1000, (y - old.y) / dt * 1000
end

local function flight(out, w, actor, now)
    local list = {}
    Shim.loose = true
    local ok, err = pcall(w.fn, actor, Shim.query(list))
    Shim.loose = false
    if not ok then error(err, 0) end
    local x, y = spot(w.e, actor)
    if x ~= x or y ~= y then return end
    local vx, vy = track(w, x, y, now)
    local s = list[1]
    if not s then return end
    if not vx then
        for _, one in ipairs(list) do
            one.t0, one.t1, one.weight, one.sure = 0, 0.3, one.high and 0.5 or 0.25, false
            out[#out + 1] = one
        end
        return
    end
    local t1, speed, goal = HORIZON, math.sqrt(vx * vx + vy * vy), actor:goal()
    if goal and speed > 2 then t1 = math.min(t1, math.sqrt((goal.X + HALF - x) ^ 2 + (goal.Y + HALF - y) ^ 2) / speed + 0.1) end
    s.kind, s.from, s.to = "circle", nil, nil
    s.x, s.y, s.radius, s.width = x, y, s.radius or s.width and s.width / 2 or 10, nil
    s.t0, s.t1, s.weight, s.sure, s.vx, s.vy = 0, t1, s.high and 1 or 0.4, true, vx, vy
    out[#out + 1] = s
end

local function centre(s)
    for _, p in ipairs(s.points or s.from and { s.from, s.to } or { s }) do p.x, p.y = p.x + HALF, p.y + HALF end
end

local function threat(s, w, skill, fog_high)
    local h = { shape = s, weight = s.weight, noroll = not s.sure or not s.high and not fog_high, quiet = false, boss = w.boss == true, source = "pattern", kind = "pattern", skill = s.clip or skill, body = 0, id = s.owner }
    h.key = "pattern:" .. h.skill
    if not s.vx then centre(s) end
    if s.vx then
        h.test, h.x, h.y, h.vx, h.vy, h.radius, h.t0, h.t1, h.immune = "shot", s.x, s.y, s.vx, s.vy, s.radius, s.t0, s.t1, false
    elseif s.impact and not s.long and s.t1 - s.impact <= BURST then
        h.test, h.t, h.slack, h.immune = "hit", s.impact, 0.12, s.sure and s.high
    else
        h.test, h.t0, h.t1, h.immune = "zone", s.t0, s.t1, false
        h.enter = s.high and s.sure and (s.clip and s.weight or s.weight * STANDING_ENTER) or 0
    end
    for _, k in ipairs({ "t0", "t1", "weight", "sure", "impact", "clip", "long", "vx", "vy", "owner" }) do s[k] = nil end
    return h
end

local function age(list, now)
    local out = {}
    for _, h in ipairs(list) do
        local dt = (now - h.read) / 1000
        local c = table.clone(h)
        c.read = now
        if c.t then c.t -= dt end
        if c.t0 then c.t0, c.t1 = math.max(0, c.t0 - dt), c.t1 - dt end
        if c.test == "shot" then
            c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt
        end
        if (c.t or c.t1) > 0 then out[#out + 1] = c end
    end
    return out
end

local function read_one(w, id, now, covered, fog_high)
    local actor = Shim.wrap(w.e, w.ao)
    local shapes = {}
    Shim.broken = false
    local ok, err
    if w.moving then
        ok, err = pcall(flight, shapes, w, actor, now)
    else
        local anim = actor:getCurrentAnimation()
        local clips = w.path and known[w.path]
        ok, err = pcall(T.collect, shapes, w.ao, w.fn, actor, HORIZON, clips and anim and clips[anim.name])
    end
    if not ok and not w.told then
        w.told = true
        core.log_warning("Bot: evade pattern " .. w.ao .. " failed: " .. tostring(err))
    end
    if (Shim.broken or not ok) and w.last and now - w.good <= KEEP_MS then
        w.last = age(w.last, now)
        return w.last
    end
    local list, hidden = {}, nil
    local skill = w.ao:match("([^/]+)$"):gsub("%.ao$", "")
    for _, s in ipairs(shapes) do
        local drop = false
        if covered and s.owner == id and s.clip and not always(s.clip) then
            if hidden == nil then hidden = covered(id, actor, w.ao) == true end
            drop = hidden
        end
        if not drop then
            local h = threat(s, w, skill, w.group == "AmanamusVoidFog" and fog_high)
            h.read = now
            list[#list + 1] = h
        end
    end
    w.last = list
    if not Shim.broken and ok then w.good = now end
    w.good = w.good or now
    return list
end

function R.update(ctx, cfg, covered)
    if not cfg.enabled then
        R.clear()
        return R.threats
    end
    local now, aid = ctx.now, ctx.area:get_id()
    if area ~= aid then
        area = aid
        forget()
    end
    local fog = modules.AmanamusVoidFog
    if type(fog) == "table" then
        fog.AmanamusVoidFogHighDanger = cfg.void_fog_high == true
        fog.AmanamusVoidFogRadius = cfg.void_fog_radius or 50
    end
    turn += 1
    Shim.turn = turn
    for id, w in pairs(waiting) do
        if now >= w.at then watch(w.e, id, now) end
    end
    if now - synced >= (hooked and RESYNC_MS or UNHOOKED_MS) then resync(now) end
    study(now)
    local on = {}
    for _, g in ipairs(GROUPS) do on[g.group] = cfg[g.key] ~= false end
    local out, active = {}, 0
    for id, w in pairs(watched) do
        if w.e:is_valid() == false then
            watched[id] = nil
        elseif on[w.group] and against_us(w) then
            active += 1
            for _, h in ipairs(read_one(w, id, now, covered, cfg.void_fog_high == true)) do out[#out + 1] = h end
        end
    end
    Shim.turn = nil
    R.threats, R.shapes, R.active = out, #out, active
    return out
end

return R
