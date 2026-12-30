local D = { live = false, why = "not asked yet", list = {}, learned = {} }

local Siphon = require("bot.evade.siphon")
local Zones = require("bot.evade.zones")

local RANGE = 120
local LIMIT = 128
local COSTLY_MS = 2
local KEEP_MS = 150
local RETRY_MS = 30000
local FAR_S = 2.4
local UNKNOWN_S = 1.3
local HEAVY_SWING = 30
local TELEPORT_RADIUS = 9
local RAYS = 10
local WAVE_BAND = 2.5
local HARD = 0.2
local BIG = 0.55
local OLD_MS = 6000
local GROUND_DPS = 0.22
local REST_WEIGHT = 0.4

local ATTACKS = { slam = true, nova = true, cone = true, beam = true, area = true }
local DEADLY = { GACountessDreamAngelSwordBlast = true, GTCountessDreamAngelHolyBeams = true, GSCountessDreamAngelHolyBeamSmall = true }
local RARITY = { normal = "white", white = "white", magic = "magic", rare = "rare", unique = "unique" }
local BASE = { white = 0.2, magic = 0.35, rare = 0.6, unique = 1 }
local PART = { melee = 0.5, projectile = 0.45, delayed = 0.8 }
local DODGED = { projectile = true, melee = true }

local rows, read_at = {}, -math.huge
local retry_at = -math.huge
local cost = 0
local seen = {}
local walls = {}
local orders = {}
local no_ground = false
local told = {}

local function rarity_of(row)
    if row.boss then return "unique" end
    return RARITY[row.rarity or ""]
end

local function from_rarity(cfg, prefix, row, fallback)
    local r = rarity_of(row)
    if not r then return fallback end
    local v = cfg[prefix .. r]
    if v == nil then return fallback end
    return v == true
end

local function wanted(cfg, row)
    local k = row.kind
    if k == "ground" then return cfg.ground ~= false end
    if DEADLY[row.skill or ""] and cfg.attacks ~= false then return true end
    if k == "projectile" then return cfg.projectiles ~= false end
    if k == "delayed" then return cfg.delayed ~= false end
    if k == "melee" then
        local basic = tostring(row.skill or ""):find("^MeleeAtAnimationSpeed") ~= nil
        if row.boss and not basic and (row.radius or row.length or 0) >= HEAVY_SWING and cfg.attacks ~= false and cfg.attack_unique ~= false then return true end
        return cfg.melee ~= false and from_rarity(cfg, "melee_", row, true)
    end
    return ATTACKS[k] == true and cfg.attacks ~= false and from_rarity(cfg, "attack_", row, true)
end
D.wanted = wanted

function D.key(row)
    return row.skill or tostring(row.kind) .. ":" .. tostring(rarity_of(row) or "?")
end

function D.weight(row)
    local base = (BASE[rarity_of(row) or ""] or 0.45) * (PART[row.kind] or 1)
    if DEADLY[row.skill or ""] then base = 1.5 end
    local known = D.learned[D.key(row)]
    return known and math.clamp(math.max(known, base * 0.4), 0.05, 1.6) or base
end

local function line_end(row, length)
    return { x = row.x + row.dir.x * length, y = row.y + row.dir.y * length }
end

function D.shape(row)
    local s, r = row.shape, row.radius
    if (s == "circle" or s == "ring" or s == "sector") and r then
        local inner = math.min(row.inner_radius or 0, r)
        if s == "circle" then inner = 0 end
        if s == "sector" and row.arc and row.dir and row.arc < 350 then
            return { kind = "sector", x = row.x, y = row.y, inner = inner, outer = math.max(r, row.inner_radius or 0), mid = math.atan2(row.dir.y, row.dir.x), half = math.rad(row.arc) / 2 }
        end
        if inner > 1 then return { kind = "ring", x = row.x, y = row.y, inner = inner, outer = math.max(r, row.inner_radius or 0) } end
        return { kind = "circle", x = row.x, y = row.y, radius = r }
    end
    if not row.dir or not row.length then return nil end
    if s == "rectangle" and row.half_width then
        return { kind = "box", from = { x = row.x, y = row.y }, to = line_end(row, row.length), width = 2 * row.half_width }
    end
    if s == "capsule" and r then return { kind = "pill", from = { x = row.x, y = row.y }, to = line_end(row, row.length), radius = r } end
    return nil
end

local function flight_end(row, left)
    local w = walls[row.id]
    if w == nil and left.n > 0 then
        left.n -= 1
        local far = math.min(row.length or RANGE, RANGE)
        local ok, ray = pcall(core.nav.raycast, { x = math.floor(row.x), y = math.floor(row.y) }, { x = math.floor(row.x + row.dir.x * far), y = math.floor(row.y + row.dir.y * far) }, { layer = "projectile" })
        w = ok and type(ray) == "table" and ray.blocked and ray.hit and { x = ray.hit.x, y = ray.hit.y } or false
        walls[row.id] = w
    end
    local reach = row.length or RANGE
    if w then reach = math.min(reach, math.max(0, (w.x - row.x) * row.dir.x + (w.y - row.y) * row.dir.y)) end
    return reach
end

local function spread(row, age, shape)
    if row.kind == "ground" or not row.radius or (row.shape ~= "circle" and row.shape ~= "ring" and row.shape ~= "sector") then return nil end
    local inner, outer = math.min(row.inner_radius or 0, row.radius), row.radius
    local bound = shape.kind == "sector" and shape or nil
    local was = seen[row.id]
    if row.active and row.progress then
        local rate = nil
        if was and was.progress and row.progress > was.progress and read_at > was.at then rate = (row.progress - was.progress) / ((read_at - was.at) / 1000) end
        if was and was.rate then rate = rate and was.rate * 0.5 + rate * 0.5 or was.rate end
        if not rate and row.lasts and row.lasts > 0 then rate = (1 - row.progress) / row.lasts end
        if not rate or rate <= 0.05 then return nil end
        if was then was.rate = rate end
        local from = -row.progress / rate - age
        return { test = "wave", x = row.x, y = row.y, r0 = inner, r1 = outer, t0 = from, t1 = from + 1 / rate, band = WAVE_BAND, shape = bound, moment = 0 }
    end
    if not row.active and row.hits_in and row.lasts and row.lasts > 0.15 and row.kind ~= "delayed" then
        local from = math.max(0, row.hits_in - age)
        return { test = "wave", x = row.x, y = row.y, r0 = inner, r1 = outer, t0 = from, t1 = from + row.lasts, band = WAVE_BAND, shape = bound, moment = from }
    end
    return nil
end

local function shot(row, age, left)
    if not row.dir or not row.speed or row.speed < 2 then return nil end
    local reach = flight_end(row, left)
    local v, till = row.speed, reach / row.speed
    if row.lasts and row.lasts > 0 then till = math.min(till, row.lasts) end
    till -= age
    if till <= 0 then return nil end
    local s = seen[row.id]
    local turn = s and s.spin and math.abs(s.spin) or 0
    return { test = "shot", x = row.x + row.dir.x * v * age, y = row.y + row.dir.y * v * age, vx = row.dir.x * v, vy = row.dir.y * v, radius = row.radius or 2, t0 = 0, t1 = till, turn = (turn > 0.25 or row.target) and math.clamp(turn, row.target and 2 or 0, 4) * v or nil }
end

local function threat(row, age, left, out)
    local shape = D.shape(row)
    local facts = row.facts or {}
    if row.kind == "projectile" then
        local h = shot(row, age, left)
        if h then
            out[#out + 1] = h
            return h
        end
        if not shape or not row.hits_in then return nil end
    end
    if not shape then return nil end
    if row.kind == "ground" then
        local h = { test = "zone", shape = shape, t0 = 0, t1 = row.permanent and math.huge or (row.lasts or 3) - age, weight = GROUND_DPS, noroll = true }
        if h.t1 <= 0 then return nil end
        out[#out + 1] = h
        return h
    end
    if facts.position == "unknown" and row.kind ~= "melee" and row.kind ~= "nova" then return nil end
    local wave = spread(row, age, shape)
    if wave then
        out[#out + 1] = wave
        return wave
    end
    local rest = row.lasts and row.lasts > 0.12 and row.kind ~= "delayed" and row.lasts or nil
    if rest and (row.active or row.hits_in) then
        local from = row.active and 0 or math.max(0, row.hits_in - age)
        if from > FAR_S then return nil end
        local h = { test = "zone", shape = shape, t0 = from, t1 = from + rest - (row.active and age or 0), weight = 0.05, full = true, moment = from }
        local s = seen[row.id]
        if row.active and row.dir and s and s.spin and math.abs(s.spin) > 0.1 then h.spin, h.px, h.py = s.spin, row.x, row.y end
        out[#out + 1] = h
        return h
    end
    local t = row.active and row.reaches_in or row.hits_in
    if not t then
        local h = { test = "zone", shape = shape, t0 = 0, t1 = UNKNOWN_S, enter = 0, weight = 1, noroll = true, guess = true }
        out[#out + 1] = h
        return h
    end
    t = math.max(0, t - age)
    if t > FAR_S then return nil end
    local h = { test = "hit", t = t, shape = shape }
    out[#out + 1] = h
    if (row.hits_left or 1) > 1 then
        local more = { test = "zone", shape = shape, t0 = t + 0.05, t1 = t + 0.15 + 0.4 * math.min(row.hits_left - 1, 3), enter = 0.5, weight = 0, part = 0.5 }
        out[#out + 1] = more
        return h, more
    end
    return h
end

local function dress(h, row, cfg, weight, quiet)
    if row.kind ~= "ground" then
        h.weight, h.enter = weight, 0
        if h.guess then
            h.weight = weight / UNKNOWN_S
            h.noroll = weight < BIG
        elseif h.full then
            h.enter, h.weight = weight * 0.6, weight * 1.2
        elseif h.part then
            h.enter, h.weight = weight * h.part, 0
        end
    end
    h.quiet, h.boss, h.kind, h.skill, h.id = quiet, row.boss == true or rarity_of(row) == "unique", row.kind, row.skill, row.id
    h.key = D.key(row)
    h.old = seen[row.id] ~= nil and read_at - seen[row.id].born > OLD_MS
    h.owner = row.source or row.entity
    h.immune = DODGED[row.kind] == true and not (row.kind == "melee" and row.boss and (row.radius or row.length or 0) >= HEAVY_SWING)
end

local function remember(now)
    for _, row in ipairs(rows) do
        local s = seen[row.id]
        if not s then
            s = { born = now }
            seen[row.id] = s
        end
        s.last = now
    end
    for id, s in pairs(seen) do
        if now - s.last > 1500 then seen[id], walls[id] = nil, nil end
    end
end

local function note_progress()
    for _, row in ipairs(rows) do
        local s = seen[row.id]
        if s then
            s.progress = row.active and row.progress or nil
            if row.dir and s.at and read_at > s.at then
                local a = math.atan2(row.dir.y, row.dir.x)
                if s.angle then
                    local turn = ((a - s.angle + math.pi) % (2 * math.pi) - math.pi) / ((read_at - s.at) / 1000)
                    if math.abs(turn) < 8 then s.spin = s.spin and s.spin * 0.4 + turn * 0.6 or turn end
                end
                s.angle = a
            end
            s.at = read_at
        end
    end
end

local function set_live(on, why)
    if D.live ~= on then
        core.log("Bot: danger radar " .. (on and "on" or "off: " .. tostring(why)))
        D.live = on
        if D.on_change then D.on_change() end
    end
    D.why = why
end

local function read(now)
    if now < retry_at then return end
    if now - read_at < (cost > COSTLY_MS and 60 or 0) then return end
    if not core.combat.get_dangers then
        rows = {}
        set_live(false, "this version of Unlisted does not have it")
        return
    end
    local kinds = { "projectile", "attack", "delayed" }
    if not no_ground then kinds[4] = "ground" end
    local started = os.clock()
    local ok, list, info = pcall(core.combat.get_dangers, { max_distance = RANGE, limit = LIMIT, kinds = kinds })
    if not ok then list, info = nil, list end
    cost = cost * 0.8 + (os.clock() - started) * 1000 * 0.2
    if not list then
        if now - read_at > KEEP_MS then rows = {} end
        if tostring(info):find("unbound", 1, true) then
            if not no_ground then
                no_ground = true
                return
            end
            retry_at = now + RETRY_MS
            set_live(false, tostring(info))
        end
        return
    end
    note_progress()
    rows, read_at = list, now
    remember(now)
    set_live(true)
    D.info = info
end

local function teleports(ctx, cfg, out)
    if cfg.attacks == false or cfg.attack_unique == false or not core.combat.get_teleport_orders then return end
    local ok, list = pcall(core.combat.get_teleport_orders)
    for _, o in ipairs(ok and type(list) == "table" and list or {}) do
        if not o.mine and o.to and math.abs(o.to.x - ctx.pos.x) < RANGE and math.abs(o.to.y - ctx.pos.y) < RANGE then
            local was = orders[o.entity_id]
            local p = tonumber(o.progress) or 0
            local rate = was and p > was.p and (p - was.p) / math.max(0.01, (ctx.now - was.at) / 1000) or was and was.rate
            orders[o.entity_id] = { p = p, at = ctx.now, rate = rate, boss = was and was.boss }
            local row = orders[o.entity_id]
            if row.boss == nil then
                local e = core.object_manager.get_entity(o.entity_id)
                row.boss = e ~= nil and e:is_hostile() == true and e:get_rarity() == "unique"
            end
            if row.boss then
                out[#out + 1] = { test = "hit", t = rate and rate > 0 and math.min(FAR_S, (1 - p) / rate) or 0.3, slack = 0.15, shape = { kind = "circle", x = o.to.x, y = o.to.y, radius = TELEPORT_RADIUS }, weight = 0.5, boss = true, kind = "teleport", key = "teleport" }
            end
        end
    end
    for id, o in pairs(orders) do
        if ctx.now - o.at > 1000 then orders[id] = nil end
    end
end

function D.collect(ctx, cfg)
    read(ctx.now)
    local out = {}
    local age = math.max(0, ctx.now - read_at) / 1000
    D.aimed = nil
    local left = { n = RAYS }
    for _, row in ipairs(rows) do
        local ok, h, more = pcall(threat, row, age, left, out)
        if row.kind == "area" and row.hits_in and cfg.projectiles ~= false and (not D.aimed or row.hits_in - age < D.aimed) then D.aimed = math.max(0, row.hits_in - age) end
        if ok and h then
            local w = D.weight(row)
            local quiet = not wanted(cfg, row)
            if quiet and cfg.hard_hits ~= false and (D.learned[D.key(row)] or 0) >= HARD then quiet = false end
            dress(h, row, cfg, w, quiet)
            if more then dress(more, row, cfg, w, quiet) end
        elseif not ok and not told[tostring(row.skill)] then
            told[tostring(row.skill)] = true
            core.log_warning("Bot: danger row " .. tostring(row.kind) .. " " .. tostring(row.skill) .. " not usable: " .. tostring(h))
        end
    end
    pcall(teleports, ctx, cfg, out)
    local okS, errS = pcall(Siphon.collect, ctx, cfg, out)
    if not okS and not told.siphon then
        told.siphon = true
        core.log_warning("Bot: mana rings not usable: " .. tostring(errS))
    end
    local okZ, errZ = pcall(Zones.collect, ctx, cfg, out)
    if not okZ and not told.zones then
        told.zones = true
        core.log_warning("Bot: damage zones not usable: " .. tostring(errZ))
    end
    D.list = out
    return out
end

function D.covers(id)
    for _, h in ipairs(D.list) do
        if h.test ~= "shot" and h.kind ~= "ground" and not h.guess and h.owner then
            local ok, eid = pcall(h.owner.get_id, h.owner)
            if ok and eid == id then return true end
        end
    end
    return false
end

function D.learn(key, share)
    local old = D.learned[key]
    local v = share * 1.25
    D.learned[key] = old and math.max(v, old * 0.75) or v
end

function D.clear()
    rows, read_at, D.list = {}, -math.huge, {}
    seen, walls, orders = {}, {}, {}
    Siphon.clear()
    Zones.clear()
end

function D.on_area()
    D.clear()
    no_ground, retry_at = false, -math.huge
end

return D
