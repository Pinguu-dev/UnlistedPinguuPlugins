local Z = {}

local OBJECTS = {
    { path = "Flamewall", without = "Flamewaller", radius = 5, name = "flame wall" },
    { path = "TornadoShotTornado", radius = 6, name = "tornado", foe = true },
    { path = "BloomPod", radius = 8, name = "spore vines" },
    { path = "HighbornSpore", radius = 8, name = "spores" },
    { path = "volcano_markers", radius = 11, name = "volcano" },
}
local DEBUFFS = {
    generic_monster_flame_wall_dot = "flame wall", tornado_shot_damaging_debuff = "tornado", rain_of_spores_vines_aura = "spore vines",
    highborn_spore_aura = "spores", fallen_god_chaos_aura = "chaos aura", twilight_convert_righteous_fire = "righteous fire",
    twilightsorceror_fire_beam_damage = "fire beam", worm_king_vomit_ground = "vomit", ground_living_blood_damage = "living blood",
}
local QUIET = { "curse", "mark", "chill", "shock", "ignite", "poison", "bleed", "slow", "hinder", "siphon", "immune", "presence", "pressure", "executioner" }
local RANGE = 60
local LIST_MS, BUFF_MS = 250, 100
local SPOT_R, SPOT_GAP, SPOT_MS, SPOT_MAX = 8, 4, 3500, 8
local WEIGHT, LASTS_S = 0.3, 3

local found, spots = {}, {}
local listed_at, buffs_at = -math.huge, -math.huge
local told = {}

local function hostile(e, o)
    local ok, v = pcall(e.is_hostile, e)
    if not ok then v = nil end
    if o.foe then return v == true end
    return v ~= false
end

local function list(now)
    if now - listed_at < LIST_MS and now >= listed_at then return end
    listed_at, found = now, {}
    for _, o in ipairs(OBJECTS) do
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = o.path, max_distance = RANGE }) or {}) do
            local path = tostring(e:get_path() or "")
            if (not o.without or not path:find(o.without, 1, true)) and not path:find("/Player/", 1, true) and hostile(e, o) then found[#found + 1] = { e = e, o = o } end
        end
    end
end

local function quiet(name)
    for _, q in ipairs(QUIET) do
        if name:find(q, 1, true) then return true end
    end
    return false
end

local function report(ctx, b, name)
    if told[name] or quiet(name) then return end
    told[name] = true
    local e = core.object_manager.get_entity(b.source)
    local p = e and e:get_position()
    core.log(string.format("Bot: in an effect the evade does not know: %s (%s) from %s, %s cells away", name, tostring(b.display_name), e and tostring(e:get_path()) or "nothing visible",
        p and string.format("%.0f", math.sqrt((p.x - ctx.pos.x) ^ 2 + (p.y - ctx.pos.y) ^ 2)) or "?"))
end

local function remember(ctx, name)
    local near = nil
    for _, s in ipairs(spots) do
        if (s.x - ctx.pos.x) ^ 2 + (s.y - ctx.pos.y) ^ 2 < SPOT_GAP * SPOT_GAP then near = s end
    end
    if not near then
        near = { x = ctx.pos.x, y = ctx.pos.y, name = name }
        spots[#spots + 1] = near
        if #spots > SPOT_MAX then table.remove(spots, 1) end
    end
    near.till = ctx.now + SPOT_MS
end

local function covered(pos)
    for _, f in ipairs(found) do
        local p = f.e:get_position()
        if p and (p.x - pos.x) ^ 2 + (p.y - pos.y) ^ 2 < (f.o.radius + 4) ^ 2 then return true end
    end
    return false
end

local function feel(ctx)
    if ctx.now - buffs_at < BUFF_MS and ctx.now >= buffs_at then return end
    buffs_at = ctx.now
    local ok, buffs = pcall(ctx.me.get_buffs, ctx.me)
    if not ok or type(buffs) ~= "table" then return end
    local mine = ctx.me:get_id()
    for _, b in ipairs(buffs) do
        local name = tostring(b.name)
        if DEBUFFS[name] then
            if not covered(ctx.pos) then remember(ctx, DEBUFFS[name]) end
        elseif b.source and b.source ~= 0 and b.source ~= mine and b.time_max == math.huge then
            report(ctx, b, name)
        end
    end
end

local function add(out, x, y, radius, name, till)
    out[#out + 1] = { test = "zone", shape = { kind = "circle", x = x, y = y, radius = radius }, t0 = 0, t1 = till, weight = WEIGHT, enter = 0, noroll = true, kind = "ground", skill = name, key = name }
end

function Z.collect(ctx, cfg, out)
    if cfg.ground == false then return end
    list(ctx.now)
    feel(ctx)
    for _, f in ipairs(found) do
        local p = f.e:get_position()
        if p then add(out, p.x, p.y, f.o.radius, f.o.name, LASTS_S) end
    end
    for i = #spots, 1, -1 do
        local s = spots[i]
        if ctx.now >= s.till then table.remove(spots, i) else add(out, s.x, s.y, SPOT_R, s.name, (s.till - ctx.now) / 1000) end
    end
end

function Z.clear()
    found, spots, listed_at, buffs_at = {}, {}, -math.huge, -math.huge
end

return Z
