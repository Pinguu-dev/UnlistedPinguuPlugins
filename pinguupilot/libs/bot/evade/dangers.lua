local D = { live = false, why = "not asked yet", due = nil, shapes = 0 }

local OWNER = "bot_dangers"
local FAST_MS = 25
local SLOW_MS = 60
local COSTLY_MS = 2
local TOO_LATE_S = 0.05
local RETRY_MS = 30000
local RANGE = 60
local LIMIT = 96
local MARGIN = 2
local TTL = 0.35
local WALK_SPEED = 14
local WALK_SPARE = 0.4
local HIGH_S = 0.6
local PROJECTILE_S = 0.9
local KEEP_S = 2.5
local TELEPORT_RADIUS = 8
local ARC_STEP = 15
local HEAVY_SWING = 30
local AHEAD_S = 1.2
local AHEAD_CELLS = 25
local AHEAD_STEP = 4
local falling = {}

local ATTACKS = { slam = true, nova = true, cone = true, beam = true }
local RARITY = { normal = "white", white = "white", magic = "magic", rare = "rare", unique = "unique" }

local at = -math.huge
local retry_at = -math.huge
local sent = false
local cost = 0

local function polar(row, angle, r)
    return { x = row.x + math.cos(angle) * r, y = row.y + math.sin(angle) * r }
end

local function sector(row)
    local arc, outer, inner = row.arc, row.radius + MARGIN, math.max(0, (row.inner_radius or 0) - MARGIN)
    local wide = math.min(360, arc + math.deg(2 * MARGIN / math.max(row.radius, 4)))
    if wide >= 350 then return inner > 1 and { kind = "ring", x = row.x, y = row.y, inner = inner, outer = outer } or { kind = "circle", x = row.x, y = row.y, radius = outer } end
    local mid, half = math.atan2(row.dir.y, row.dir.x), math.rad(wide) / 2
    local steps = math.max(2, math.ceil(wide / ARC_STEP))
    local points = {}
    for i = 0, steps do points[#points + 1] = polar(row, mid - half + 2 * half * i / steps, outer) end
    if inner > 1 then
        for i = steps, 0, -1 do points[#points + 1] = polar(row, mid - half + 2 * half * i / steps, inner) end
    else
        points[#points + 1] = { x = row.x - math.cos(mid) * MARGIN, y = row.y - math.sin(mid) * MARGIN }
    end
    return { kind = "polygon", points = points }
end

function D.shape(row)
    local s, r = row.shape, row.radius
    if s == "circle" and r then return { kind = "circle", x = row.x, y = row.y, radius = r + MARGIN } end
    if s == "ring" and r then
        local inner = (row.inner_radius or 0) - MARGIN
        if inner <= 1 then return { kind = "circle", x = row.x, y = row.y, radius = r + MARGIN } end
        return { kind = "ring", x = row.x, y = row.y, inner = inner, outer = r + MARGIN }
    end
    if not row.dir then return nil end
    if s == "sector" and r and row.arc then return sector(row) end
    if not row.length then return nil end
    local length = row.length + MARGIN
    local to = { x = row.x + row.dir.x * length, y = row.y + row.dir.y * length }
    if s == "rectangle" and row.half_width then
        return { kind = "box", from = { x = row.x, y = row.y }, to = to, width = 2 * (row.half_width + MARGIN) }
    end
    if s == "capsule" and r then return { kind = "pill", from = { x = row.x, y = row.y }, to = to, radius = r + MARGIN } end
    return nil
end

function D.exit_time(row, pos)
    local dx, dy = pos.x - row.x, pos.y - row.y
    local way
    if row.shape == "rectangle" or row.shape == "capsule" then
        way = (row.half_width or row.radius or 0) - math.abs(dx * (row.dir and row.dir.y or 0) - dy * (row.dir and row.dir.x or 0))
    else
        way = (row.radius or 0) - math.sqrt(dx * dx + dy * dy)
    end
    return math.max(0, way + MARGIN) / WALK_SPEED
end

function D.walk_time(from, to)
    local dx, dy = to.x - from.x, to.y - from.y
    return math.sqrt(dx * dx + dy * dy) / WALK_SPEED
end

local function from_rarity(cfg, prefix, row, fallback)
    if row.boss then return cfg[prefix .. "unique"] ~= false end
    local r = RARITY[row.rarity or ""]
    if not r then return fallback end
    local v = cfg[prefix .. r]
    if v == nil then return fallback end
    return v == true
end

local function wanted(cfg, row)
    local k = row.kind
    if k == "projectile" then return cfg.projectiles ~= false end
    if k == "delayed" then return cfg.delayed ~= false end
    local basic = tostring(row.skill or ""):find("^MeleeAtAnimationSpeed") ~= nil
    if k == "melee" and row.boss and not basic and (row.radius or row.length or 0) >= HEAVY_SWING and cfg.attacks ~= false and cfg.attack_unique ~= false then return true end
    if k == "melee" then return cfg.melee ~= false and from_rarity(cfg, "melee_", row, true) end
    return ATTACKS[k] == true and cfg.attacks ~= false and from_rarity(cfg, "attack_", row, false)
end

local function kinds_of(cfg)
    local out = {}
    if cfg.projectiles ~= false then out[#out + 1] = "projectile" end
    if cfg.delayed ~= false then out[#out + 1] = "delayed" end
    if cfg.melee ~= false or cfg.attacks ~= false and cfg.attack_unique ~= false then out[#out + 1] = "melee" end
    if cfg.attacks ~= false then
        for k in pairs(ATTACKS) do out[#out + 1] = k end
    end
    return out
end

local function behind_wall(row, pos)
    local r = core.nav.projectile_los({ x = math.floor(row.x), y = math.floor(row.y) }, { x = math.floor(pos.x), y = math.floor(pos.y) })
    return type(r) == "table" and r.blocked == true
end

local function hit_time(row)
    if row.active and row.reaches_in then return row.reaches_in end
    return row.hits_in
end

local function publish(list)
    if #list > 0 or sent then
        core.nav.set_danger_shapes(OWNER, list)
        sent = #list > 0
    end
    D.shapes = #list
end

function D.clear()
    publish({})
    D.due, falling = nil, {}
end

local function set_live(on, why)
    if D.live ~= on then
        core.log("Bot: danger radar " .. (on and "on" or "off: " .. tostring(why)))
        D.live = on
        if D.on_change then D.on_change() end
    end
    D.why = why
end

local function teleports(cfg, pos, list)
    if cfg.attacks == false or not core.combat.get_teleport_orders then return end
    for _, o in ipairs(core.combat.get_teleport_orders() or {}) do
        if not o.mine and D.walk_time(pos, o.to) * WALK_SPEED < RANGE then
            local e = core.object_manager.get_entity(o.entity_id)
            if e and e:is_hostile() == true and e:get_rarity() == "unique" and cfg.attack_unique ~= false then
                list[#list + 1] = { kind = "circle", x = o.to.x, y = o.to.y, radius = TELEPORT_RADIUS, high = false, ttl = TTL, label = "teleport" }
            end
        end
    end
end

function D.update(ctx, cfg)
    if ctx.now - at < (cost > COSTLY_MS and SLOW_MS or FAST_MS) then return end
    at = ctx.now
    local kinds = kinds_of(cfg)
    if not cfg.enabled or #kinds == 0 then
        D.clear()
        return
    end
    if not core.combat.get_dangers then
        set_live(false, "this version of Unlisted does not have it")
        return
    end
    if ctx.now < retry_at then return end
    local started = os.clock()
    local rows, info = core.combat.get_dangers({ max_distance = RANGE, limit = LIMIT, kinds = kinds })
    cost = cost * 0.8 + (os.clock() - started) * 1000 * 0.2
    if not rows then
        D.clear()
        if tostring(info):find("unbound", 1, true) then
            retry_at = ctx.now + RETRY_MS
            set_live(false, info)
        end
        return
    end
    set_live(true)
    local react = tonumber(cfg.react) or 1
    local list, due = {}, nil
    falling = {}
    for _, row in ipairs(rows) do
        local stale=false
        if row.kind=="melee" then
            local t=hit_time(row)
            if t and t < -0.1 and not row.active then stale=true end
            local id=row.entity_id
            if id then
                local source=core.object_manager.get_entity(id)
                if source and source:is_alive()==false then stale=true end
            end
        end
        -- Only suppress basic melee (already filtered below) and confirmed
        -- ordinary point projectiles from local packs when defenses are good.
        -- Unknown sources, elite projectiles and telegraphed areas stay live.
        local source=row.entity_id and core.object_manager.get_entity(row.entity_id)
        local ordinary=row.rarity=="normal" or row.rarity=="white" or row.rarity=="magic"
        if not ordinary and source then
            local rarity=source:get_rarity()
            ordinary=rarity=="normal" or rarity=="white" or rarity=="magic"
        end
        if not stale and row.kind=="projectile" and ordinary and not row.boss and ctx.pilot
            and ctx.pilot.sand_unbuffed and ctx.pilot.sand_unbuffed() and ctx.pilot.sand_defensive_ready
            and ctx.pilot.sand_defensive_ready() and source then
            local p=source:get_position()
            if p and (p.x-ctx.pos.x)^2+(p.y-ctx.pos.y)^2<=25^2 and (row.radius or 0)<=5 then stale=true end
        end
        local shape = not stale and wanted(cfg, row) and row.confidence ~= "unknown" and D.shape(row)
        if shape then
            local t = hit_time(row)
            local keep, high = t == nil or t <= KEEP_S, false
            if row.kind == "projectile" then
                keep = row.hits_player and (t == nil or t <= PROJECTILE_S and t >= TOO_LATE_S) and not behind_wall(row, ctx.pos)
                high = keep and (t == nil or t <= HIGH_S)
            elseif row.hits_player then
                keep = t == nil or t <= math.max(react, D.exit_time(row, ctx.pos) + WALK_SPARE)
                high = keep
                -- Ordinary melee swings are not a reason to repeatedly
                -- interrupt the Sand build's close-range damage. Real boss,
                -- rare, area and projectile hazards keep their full priority.
                if ctx.pilot and ctx.pilot.sand_defensive_ready and ctx.pilot.sand_defensive_ready() and row.kind=="melee" and not row.boss and (row.rarity=="normal" or row.rarity=="white" or row.rarity=="magic") and tostring(row.skill or ""):find("^MeleeAtAnimationSpeed") then
                    keep=false; high=false
                end
            end
            if t and t <= AHEAD_S and row.kind ~= "projectile" and (shape.kind == "circle" or shape.kind == "ring") then falling[#falling + 1] = shape end
            if keep then
                shape.high, shape.ttl, shape.label = high, TTL, row.kind
                list[#list + 1] = shape
                if row.hits_player and (not due or (t or 0) < (due.t or 0)) then due = { t = t, kind = row.kind, skill = row.skill, boss = row.boss == true } end
            end
        end
    end
    teleports(cfg, ctx.pos, list)
    D.due = due
    publish(list)
end

function D.ahead(from, to)
    if #falling == 0 then return false end
    local dx, dy = to.x - from.x, to.y - from.y
    local len = math.sqrt(dx * dx + dy * dy)
    local reach = math.min(len, AHEAD_CELLS)
    for r = 0, reach, AHEAD_STEP do
        local x, y = from.x + dx * r / math.max(len, 1), from.y + dy * r / math.max(len, 1)
        for _, s in ipairs(falling) do
            local d = math.sqrt((s.x - x) ^ 2 + (s.y - y) ^ 2)
            if d <= (s.radius or s.outer) and d >= (s.inner or 0) then return true end
        end
    end
    return false
end

function D.can_walk(from, to)
    local t = D.due and D.due.t
    return t ~= nil and D.walk_time(from, to) + 0.15 < t
end

function D.note()
    local d = D.due
    if not d then return nil end
    return d.kind .. (d.skill and " " .. d.skill or "") .. (d.t and string.format(" in %.1f s", d.t) or "")
end

return D
