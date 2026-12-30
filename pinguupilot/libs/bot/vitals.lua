local V = {}

local STAT_MS = 1000
local COST_MS = 1000
local NEAR_FLAT, NEAR_SHARE = 12, 0.06
local SWAP_ROOM = 1.3
local FALL_MS, FALL_LEAST = 1500, 0.005
local MELT_SHARE, MELT_HITS, MELT_BELOW, MELT_WELL, MELT_HOLD_MS = 0.3, 3, 0.8, 0.9, 1200
local MANA_STATS = { "damage_removed_from_mana_before_life_%", "base_damage_removed_from_mana_before_life_%" }

local stat = { at = -math.huge, part = 0, told = nil }
local costs = { at = -math.huge, list = {} }
local falls, melt_at = {}, -math.huge

local function number(v)
    return tonumber(v) or 0
end

local function mana_part(me)
    local now = core.get_update_time()
    if now - stat.at < STAT_MS and now >= stat.at then return stat.part end
    stat.at = now
    local best = 0
    for _, key in ipairs(MANA_STATS) do
        local ok, v = pcall(me.get_stat, me, key)
        if ok and type(v) == "number" and v > best then best = v end
    end
    stat.part = math.min(1, best / 100)
    if best > 0 and stat.told ~= best then
        stat.told = best
        core.log("Bot: " .. best .. "% of the damage goes to mana before life, mana counts as protection")
    end
    return stat.part
end

V.mana_part = mana_part

function V.behind_mana(life, mana, part)
    if part <= 0 then return life end
    if part >= 1 then return life + mana end
    return math.min(life / (1 - part), life + mana)
end

function V.read(me)
    local ok, v = pcall(me.get_vitals, me)
    if not ok or type(v) ~= "table" or type(v.life) ~= "table" then return nil end
    local es, mana, ward = v.energy_shield or {}, v.mana or {}, v.ward or {}
    local part = mana_part(me)
    local out = {
        life = number(v.life.current), life_max = math.max(0, number(v.life.max) - number(v.life.reserved)),
        es = number(es.current), es_max = math.max(0, number(es.max) - number(es.reserved)),
        mana = number(mana.current), mana_max = math.max(0, number(mana.max) - number(mana.reserved)),
        part = part, ward = number(ward.current),
    }
    out.left = number(ward.current) + out.es + V.behind_mana(out.life, out.mana, part)
    out.full = number(ward.max) + out.es_max + V.behind_mana(out.life_max, out.mana_max, part)
    out.share = out.full > 0 and math.min(1, out.left / out.full) or 1
    out.body = out.life_max > 0 and math.min(1, V.behind_mana(out.life, out.mana, part) / math.max(1, V.behind_mana(out.life_max, out.mana_max, part))) or 1
    return out
end

local function skill_costs(now)
    if now - costs.at < COST_MS and now >= costs.at then return costs.list end
    costs.at, costs.list = now, {}
    for _, s in ipairs(require("snapshot").skills() or {}) do
        local c = s.cost
        if type(c) == "table" and number(c.mana) + number(c.life) + number(c.es) > 0 then
            costs.list[#costs.list + 1] = { mana = number(c.mana), body = number(c.life) + number(c.es) }
        end
    end
    return costs.list
end

local function close(a, b)
    return math.abs(a - b) <= math.max(NEAR_FLAT, b * NEAR_SHARE)
end

function V.spent(was, v)
    if not was or v.ward < was.ward - 1 then return false end
    local mana, body = was.mana - v.mana, was.life + was.es - v.life - v.es
    if mana < 1 and body < 1 then return false end
    if was.full > v.full and mana + body <= (was.full - v.full) * SWAP_ROOM then return true end
    local shielded = v.part >= 1 and v.mana > 0 and body >= 5
    local function fits(m, b)
        if close(mana, m) and (close(body, b) or body < 1) then return true end
        return shielded and m > 0 and b > 0 and mana >= m * 0.6 and mana <= m * 1.2 and body >= b * 0.5 and body <= b * 1.2
    end
    local list = skill_costs(core.get_update_time())
    for i, c in ipairs(list) do
        if fits(c.mana, c.body) then return true end
        for k = i, #list do
            local o = list[k]
            if c.body > 0 and o.body > 0 and body >= 5 and fits(c.mana + o.mana, c.body + o.body) then return true end
        end
    end
    return false
end

function V.lost(now)
    local sum, n = 0, 0
    for i = #falls, 1, -1 do
        if now - falls[i].at > FALL_MS or now < falls[i].at then
            table.remove(falls, i)
        else
            sum += falls[i].share
            n += 1
        end
    end
    return sum, n
end

function V.track(was, v, now)
    if not was or v.spent or v.full <= 0 then return end
    local share = (math.min(was.left, was.full) - math.min(v.left, v.full)) / v.full
    if share >= FALL_LEAST and was.full == v.full then falls[#falls + 1] = { at = now, share = share } end
end

function V.melting(v, now)
    local sum, n = V.lost(now)
    if sum >= MELT_SHARE and n >= MELT_HITS and v.share < MELT_BELOW then melt_at = now end
    return now - melt_at < MELT_HOLD_MS and now >= melt_at and v.share < MELT_WELL
end

function V.share(me)
    local v = V.read(me)
    return v and v.share or 1
end

return V
