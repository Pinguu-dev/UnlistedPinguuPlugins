local Vitals = require("bot.vitals")

local S = { INNER = 30, OUTER = 46, BUFF = "monster_mod_mana_siphoner" }

local PATH = "MonsterMods/ManaSiphoner"
local GROUND = "LightningGround"
local RANGE = 110
local LIST_MS, STATE_MS = 250, 100
local LASTS_S = 2.5
local WEIGHT, MANA_WEIGHT = 0.3, 0.9
local ENTER = 0.05

local EDGE, INNER_MIN, OUTER_MAX, NEAR = 2, 8, 60, 70

local rings = {}
local listed_at = -math.huge
local drained = nil

local function measure(ctx, near, d)
    local ok, has = pcall(ctx.me.has_buff, ctx.me, S.BUFF)
    has = ok and has == true
    local first = has and drained == false
    drained = has
    if not first or near ~= 1 then return end
    if d >= S.OUTER then S.OUTER = math.min(OUTER_MAX, math.ceil(d) + EDGE) elseif d <= S.INNER then S.INNER = math.max(INNER_MIN, math.floor(d) - EDGE) end
    core.log(string.format("Bot: mana ring drains at %.1f cells, staying out of %d to %d", d, S.INNER, S.OUTER))
end

local function active(e)
    local ok, sm = pcall(e.get_state_machine, e)
    return not (ok and type(sm) == "table" and tonumber(sm.donut) == 0)
end

local function list(now)
    if now - listed_at < LIST_MS and now >= listed_at then return end
    listed_at = now
    local known = {}
    for _, r in ipairs(rings) do known[r.id] = r end
    rings = {}
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = PATH, max_distance = RANGE }) or {}) do
        local id = e:get_id()
        if id and e:is_hostile() ~= false and not tostring(e:get_path() or ""):find(GROUND, 1, true) then
            local r = known[id] or { id = id, at = -math.huge }
            r.e = e
            rings[#rings + 1] = r
        end
    end
end

function S.collect(ctx, cfg, out)
    if cfg.siphon == false then return end
    list(ctx.now)
    if #rings == 0 then return end
    local weight = WEIGHT + MANA_WEIGHT * Vitals.mana_part(ctx.me)
    local near, at = 0, nil
    for _, r in ipairs(rings) do
        if ctx.now - r.at > STATE_MS then
            r.at, r.on = ctx.now, r.e:is_alive() ~= false and active(r.e)
        end
        local p = r.on and r.e:get_position()
        if p then
            local d = math.sqrt((p.x - ctx.pos.x) ^ 2 + (p.y - ctx.pos.y) ^ 2)
            if d < NEAR then near, at = near + 1, d end
            out[#out + 1] = {
                test = "zone", shape = { kind = "ring", x = p.x, y = p.y, inner = S.INNER, outer = S.OUTER }, t0 = 0, t1 = LASTS_S,
                enter = ENTER, weight = weight, kind = "siphon", key = "mana siphon", id = "siphon" .. r.id,
            }
        end
    end
    if at then measure(ctx, near, at) else drained = nil end
end

function S.clear()
    rings, listed_at, drained = {}, -math.huge, nil
end

return S
