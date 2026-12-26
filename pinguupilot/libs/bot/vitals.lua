local V = {}

local STAT_MS = 1000
local MANA_STATS = { "damage_removed_from_mana_before_life_%", "base_damage_removed_from_mana_before_life_%" }

local stat = { at = -math.huge, part = 0, told = nil }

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
        part = part,
    }
    out.left = number(ward.current) + out.es + V.behind_mana(out.life, out.mana, part)
    out.full = number(ward.max) + out.es_max + V.behind_mana(out.life_max, out.mana_max, part)
    out.share = out.full > 0 and math.min(1, out.left / out.full) or 1
    out.body = out.life_max > 0 and math.min(1, V.behind_mana(out.life, out.mana, part) / math.max(1, V.behind_mana(out.life_max, out.mana_max, part))) or 1
    return out
end

function V.share(me)
    local v = V.read(me)
    return v and v.share or 1
end

return V
