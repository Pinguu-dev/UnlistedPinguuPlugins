local checker = require("regex").checker()

local Recipe = {
    class = "Map", one = "waystone", many = "waystones", group_key = "tiers", group_title = "Tiers", group_columns = 8, group_ranges = true, side = 3, sorts = true,
    blind = true, scores = true, fresh_only = true, limits = { "exalt", "chaos", "vaal" }, banned_title = "Never these mods", regex_hint = '"effectiveness" "!burning"', closed_text = "Your waystones stay in the stash. The orbs come to them.",
}

local MAX_MODS = 6
local RANK = { normal = 1, magic = 2, rare = 3 }

Recipe.GOALS = {
    { key = "quick", title = "Quick and cheap", text = "Rare with 4 mods, no Exalted Orbs", mods = 4, orbs = { "alch" } },
    { key = "juice", title = "Full juice", text = "Rare with all 6 mods", mods = 6, orbs = { "alch", "exalt" } },
    { key = "corrupt", title = "Juice and corrupt", text = "All 6 mods, then a Vaal Orb", mods = 6, orbs = { "alch", "exalt", "vaal" } },
}

Recipe.MODS = {
    { "MapPlayerRecoveryRate", "Less recovery", suffix = true, drop = 20, bonus = "item_rarity", amount = 15 },
    { "MapPlayerMaximumResists", "Lower max resistances", suffix = true, drop = 25, bonus = "pack_size", amount = 10 },
    { "MapMonstersElementalPenetration", "Elemental penetration", suffix = false, drop = 20, bonus = "item_rarity", amount = 16 },
    { "MapPlayerElementalWeakness", "Elemental Weakness", suffix = true, drop = 20, bonus = "item_rarity", amount = 13 },
    { "MapPlayerTemporalChains", "Temporal Chains", suffix = true, drop = 20, bonus = "pack_size", amount = 8 },
    { "MapPlayerEnfeeble", "Enfeeble", suffix = true, drop = 20, bonus = "monster_effectiveness", amount = 16 },
    { "MapPlayerCooldownRecovery", "Slower cooldowns", suffix = true, drop = 15, bonus = "item_rarity", amount = 12 },
    { "MapPlayerFlaskChargeGain", "Fewer flask charges", suffix = true, drop = 15, bonus = "pack_size", amount = 7 },
    { "MapMonsterCritIncrease", "Monster crits", suffix = false, drop = 15, bonus = "pack_size", amount = 9 },
    { "MapMonsterDamageIncrease", "Monster damage", suffix = false, drop = 20, bonus = "monster_rarity", amount = 25 },
    { "MapMonsterDamageAsChaos", "Extra chaos damage", suffix = false, drop = 15, bonus = "item_rarity", amount = 15 },
    { "MapMonsterDamageAsFire", "Extra fire damage", suffix = false, drop = 15, bonus = "monster_effectiveness", amount = 16 },
    { "MapMonsterDamageAsCold", "Extra cold damage", suffix = false, drop = 15, bonus = "item_rarity", amount = 14 },
    { "MapMonsterDamageAsLightning", "Extra lightning damage", suffix = false, drop = 15, bonus = "pack_size", amount = 8 },
    { "MapMonsterSpeedIncrease", "Faster monsters", suffix = false, drop = 25, bonus = "pack_size", amount = 9 },
    { "MapMonsterAdditionalProjectiles", "Extra projectiles", suffix = false, drop = 25, bonus = "pack_size", amount = 9, special = true },
    { "MapMonsterIncreasedAreaOfEffect", "Larger monster areas", suffix = true, drop = 20, special = true },
    { "MapMonsterLifeIncrease", "Monster life", suffix = false, drop = 15, bonus = "monster_rarity", amount = 23 },
    { "MapMonsterElementalResistances", "Monster resistances", suffix = true, drop = 10, bonus = "item_rarity", amount = 14 },
    { "MapMonsterArmoured", "Armoured monsters", suffix = true, drop = 15, bonus = "monster_rarity", amount = 18 },
    { "MapMonsterEvasive", "Evasive monsters", suffix = true, drop = 15, bonus = "pack_size", amount = 6 },
    { "MapMonsterEnergyShield", "Monster energy shield", suffix = true, drop = 15, bonus = "item_rarity", amount = 13 },
    { "MapMonsterPoisoning", "Poisoning monsters", suffix = false, drop = 10, bonus = "pack_size", amount = 7 },
    { "MapMonsterBleeding", "Bleeding hits", suffix = false, drop = 10, bonus = "monster_effectiveness", amount = 13 },
    { "MapMonsterArmourBreak", "Armour break", suffix = false, drop = 10, bonus = "monster_rarity", amount = 19 },
    { "MapMonsterAccuracy", "Monster accuracy", suffix = false, drop = 10, bonus = "pack_size", amount = 7 },
    { "MapMonsterStunBuildup", "More stuns", suffix = false, drop = 15, bonus = "monster_effectiveness", amount = 13 },
    { "MapMonsterElementAilmentChance", "More ailments", suffix = true, drop = 15, bonus = "item_rarity", amount = 11 },
    { "MapMonsterStunAilmentThreshold", "Stun and ailment threshold", suffix = true, drop = 10, bonus = "monster_effectiveness", amount = 13 },
    { "MapMonstersBaseSelfCriticalMultiplier", "Less crit damage taken", suffix = true, drop = 10, bonus = "monster_rarity", amount = 18 },
    { "MapMonstersCurseEffectOnSelf", "Curse resistance", suffix = true, drop = 10, bonus = "item_rarity", amount = 10 },
    { "MapSpreadBurningGround", "Burning ground", suffix = true, drop = 15, bonus = "monster_effectiveness", amount = 15 },
    { "MapSpreadChilledGround", "Chilled ground", suffix = true, drop = 15, bonus = "item_rarity", amount = 12 },
    { "MapSpreadShockedGround", "Shocked ground", suffix = true, drop = 15, bonus = "pack_size", amount = 7 },
}

Recipe.BONUSES = {
    { key = "monster_effectiveness", label = "Monster effectiveness", short = "Effectiveness", top = 80 },
    { key = "pack_size", label = "Pack size", short = "Pack size", top = 50 },
    { key = "monster_rarity", label = "Monster rarity", short = "Monster rarity", top = 110 },
    { key = "item_rarity", label = "Item rarity", short = "Item rarity", top = 80 },
    { key = "waystone_drop_chance", label = "Waystone drop chance", short = "Drop chance", top = 120 },
}

local MOD, LABEL, BONUS_LABEL = {}, {}, {}
for _, m in ipairs(Recipe.MODS) do MOD[m[1]], LABEL[m[1]] = m, m[2] end
for _, b in ipairs(Recipe.BONUSES) do BONUS_LABEL[b.key] = b.label end

local function gives(mod, key)
    if key == "waystone_drop_chance" then return mod.drop end
    return mod.bonus == key and mod.amount or 0
end

function Recipe.goal(key)
    for _, g in ipairs(Recipe.GOALS) do
        if g.key == key then return g end
    end
    return Recipe.GOALS[2]
end

local function scoring(cfg)
    if not cfg.score or not cfg.score.on then return nil end
    for _, b in ipairs(Recipe.BONUSES) do
        if (cfg.score.weights[b.key] or 0) > 0 then return cfg.score end
    end
    return nil
end

local typical, typical_of = 1, nil

local function mod_worth(mod, weights)
    local sum = 0
    for _, b in ipairs(Recipe.BONUSES) do sum += (weights[b.key] or 0) * gives(mod, b.key) / b.top end
    return sum
end

local function scale(cfg)
    local weights, count = cfg.score.weights, Recipe.goal(cfg.goal).mods
    local parts = { count }
    for _, b in ipairs(Recipe.BONUSES) do parts[#parts + 1] = weights[b.key] or 0 end
    local key = table.concat(parts, ":")
    if key ~= typical_of then
        local sum, n = 0, 0
        for _, mod in ipairs(Recipe.MODS) do
            if not mod.special then
                sum += mod_worth(mod, weights)
                n += 1
            end
        end
        typical, typical_of = sum / n * count, key
    end
    return 100 / typical
end

local function raw_points(w, cfg)
    local sum = 0
    for _, b in ipairs(Recipe.BONUSES) do sum += (cfg.score.weights[b.key] or 0) * w.bonus[b.key] / b.top end
    return sum * scale(cfg)
end

function Recipe.rating(w, cfg)
    for _, b in ipairs(Recipe.BONUSES) do
        if (cfg.score.weights[b.key] or 0) > 0 then return math.floor(raw_points(w, cfg) + 0.5) end
    end
    return nil
end

function Recipe.points(w, cfg)
    return scoring(cfg) and math.floor(raw_points(w, cfg) + 0.5) or nil
end

local TIERS = {}
for tier = 1, 16 do TIERS[tier] = { key = tier, label = tostring(tier), base = "Metadata/Items/Maps/MapKeyTier" .. tier } end

function Recipe.groups()
    return TIERS
end

function Recipe.sections()
    return { { title = "Mods", mods = Recipe.MODS } }
end

function Recipe.below(mod)
    if mod.bonus then
        for _, b in ipairs(Recipe.BONUSES) do
            if b.key == mod.bonus then return "+" .. mod.amount .. " % " .. b.short:lower() end
        end
    end
    return "+" .. mod.drop .. " % drop chance"
end

function Recipe.parents(states)
    for _, s in ipairs(states) do
        if s.layout == "map" and not s.hidden and not s.parent then return { s } end
    end
    return {}
end

function Recipe.problem(parents)
    return #parents == 0 and "You have no Maps stash tab." or nil
end

function Recipe.holds(state, parents)
    if parents[state.parent] == true then return true end
    return state.layout == "grid" and not state.hidden and not state.parent and not tostring(state.name):lower():find("remove%-only")
end

local HIDDEN = {
    "^%d+%% more Pack size$", "^%d+%% more Waystones found in Area$", "^%d+%% more Rarity of Items found in this Area$",
    "^%d+%% more Magic and Rare Monsters$", "^Rare Monsters have %d+%% more chance of Monster Modifiers$", "^Monsters have %d+%% more Effectiveness$",
}
local HEADER = {
    { "monster_level", "monster level: %d" }, { "revives", "revives available: %d" }, { "monster_effectiveness", "monster effectiveness: +%d%%" },
    { "pack_size", "pack size: +%d%%" }, { "monster_rarity", "monster rarity: +%d%%" }, { "item_rarity", "item rarity: +%d%%" },
    { "waystone_drop_chance", "waystone drop chance: +%d%%" },
}

local function shown(line)
    for _, p in ipairs(HIDDEN) do
        if line:match(p) then return false end
    end
    return true
end

local function lines_of(row)
    local out = { tostring(row.name):lower(), "rarity: " .. tostring(row.rarity) }
    for _, h in ipairs(HEADER) do
        local value = row.properties and row.properties[h[1]]
        if value and (value ~= 0 or h[1] == "revives") then out[#out + 1] = string.format(h[2], value) end
    end
    for _, m in ipairs(row.mods or {}) do
        for _, line in ipairs(type(m.text) == "table" and m.text or {}) do
            if shown(line) then out[#out + 1] = line:lower() end
        end
    end
    if row.corrupted then out[#out + 1] = "corrupted" end
    if row.identified == false then out[#out + 1] = "unidentified" end
    return out
end

function Recipe.read(row, record)
    local mods, parts = {}, {}
    for _, m in ipairs(row.mods or {}) do
        if not m.implicit and not m.enchant then
            local stem = tostring(m.id):gsub("%d+$", "")
            local text = type(m.text) == "table" and table.concat(m.text, ", ") or nil
            mods[#mods + 1] = { stem = stem, label = LABEL[stem] or text or tostring(m.name or m.id), text = text, suffix = m.kind == "suffix" }
            parts[#parts + 1] = tostring(m.id) .. table.concat(m.values or {}, ",")
        end
    end
    local p = row.properties or {}
    local tier = row.tier or tonumber(tostring(row.id):match("MapKeyTier(%d+)")) or 0
    return {
        key = record .. ":" .. row.x .. ":" .. row.y, record = record, x = row.x, y = row.y, base = row.id, row = row, name = tostring(row.name), visual_id = row.visual_id,
        group = tier, order = tier, title = "Tier " .. tier, rarity = row.rarity, identified = row.identified ~= false, corrupted = row.corrupted == true,
        mods = mods, lines = lines_of(row), readable = row.rarity ~= nil and row.mods_complete ~= false,
        bonus = {
            monster_effectiveness = p.monster_effectiveness or 0, pack_size = p.pack_size or 0, monster_rarity = p.monster_rarity or 0,
            item_rarity = p.item_rarity or 0, waystone_drop_chance = p.waystone_drop_chance or 0,
        },
        sig = table.concat({ tostring(row.rarity), tostring(row.identified), tostring(row.corrupted), table.concat(parts, "|") }, "/"),
    }
end

function Recipe.banned(w, cfg)
    for _, m in ipairs(w.mods) do
        if cfg.banned[m.stem] then return m end
    end
    return nil
end

function Recipe.wanted(stem, cfg)
    if cfg.want_mods[stem] then return true end
    local mod = MOD[stem]
    if scoring(cfg) then return mod ~= nil and mod.bonus ~= nil and (cfg.score.weights[mod.bonus] or 0) > 0 end
    return mod ~= nil and mod.bonus ~= nil and cfg.want_bonus[mod.bonus] ~= nil
end

local function missing(w, cfg)
    local have = {}
    for _, m in ipairs(w.mods) do have[m.stem] = true end
    for _, m in ipairs(Recipe.MODS) do
        if cfg.want_mods[m[1]] and not have[m[1]] then return "No " .. m[2] end
    end
    if scoring(cfg) then
        local points = Recipe.points(w, cfg)
        return points < cfg.score.min and points .. " of " .. cfg.score.min .. " points" or nil
    end
    for _, b in ipairs(Recipe.BONUSES) do
        local min = cfg.want_bonus[b.key]
        if min and w.bonus[b.key] < min then return b.label .. " " .. w.bonus[b.key] .. " %" end
    end
    return nil
end

local function best_left(have, free, cfg, worth)
    local best, sum = { [true] = {}, [false] = {} }, 0
    for _, mod in ipairs(Recipe.MODS) do
        local amount = worth(mod)
        if amount > 0 and not have[mod[1]] and not cfg.banned[mod[1]] then table.insert(best[mod.suffix], amount) end
    end
    for side, list in pairs(best) do
        table.sort(list, function(a, b) return a > b end)
        for i = 1, math.min(free[side], #list) do sum += list[i] end
    end
    return sum
end

local function out_of_reach(w, cfg)
    local have, free = {}, { [true] = MAX_MODS / 2, [false] = MAX_MODS / 2 }
    for _, m in ipairs(w.mods) do
        have[m.stem] = true
        free[m.suffix] -= 1
    end
    local need = { [true] = 0, [false] = 0 }
    for stem in pairs(cfg.want_mods) do
        if not have[stem] then
            local mod = MOD[stem]
            need[mod.suffix] += 1
            if need[mod.suffix] > free[mod.suffix] then return "No room left for " .. mod[2] end
        end
    end
    if scoring(cfg) then
        local left = best_left(have, free, cfg, function(mod) return mod_worth(mod, cfg.score.weights) end) * scale(cfg)
        return raw_points(w, cfg) + left + 0.5 < cfg.score.min and "Cannot reach " .. cfg.score.min .. " points" or nil
    end
    for key, min in pairs(cfg.want_bonus) do
        local left = best_left(have, free, cfg, function(mod) return gives(mod, key) end)
        if w.bonus[key] + left < min then return "No room left for " .. BONUS_LABEL[key] end
    end
    return nil
end

local function draw_mods(count, pool)
    local left, sides, out = table.clone(pool), { [true] = 0, [false] = 0 }, {}
    while #out < count and #left > 0 do
        local i = math.random(#left)
        local mod = left[i]
        left[i] = left[#left]
        left[#left] = nil
        if sides[mod.suffix] < MAX_MODS / 2 then
            sides[mod.suffix] += 1
            out[#out + 1] = mod
        end
    end
    return out
end

function Recipe.chance(cfg)
    local score = scoring(cfg)
    if not score and next(cfg.want_mods) == nil and next(cfg.want_bonus) == nil and next(cfg.banned) == nil then return nil end
    local pool, hits, tries = {}, 0, 1200
    local factor = score and scale(cfg)
    for _, m in ipairs(Recipe.MODS) do
        if not m.special then pool[#pool + 1] = m end
    end
    local count = Recipe.goal(cfg.goal).mods
    for _ = 1, tries do
        local have, bonus, points, ok = {}, {}, 0, true
        for _, mod in ipairs(draw_mods(count, pool)) do
            have[mod[1]] = true
            ok = ok and not cfg.banned[mod[1]]
            if score then
                points += mod_worth(mod, score.weights) * factor
            else
                for key in pairs(cfg.want_bonus) do bonus[key] = (bonus[key] or 0) + gives(mod, key) end
            end
        end
        for stem in pairs(cfg.want_mods) do ok = ok and have[stem] == true end
        if score then
            ok = ok and math.floor(points + 0.5) >= score.min
        else
            for key, min in pairs(cfg.want_bonus) do ok = ok and bonus[key] >= min end
        end
        if ok then hits += 1 end
    end
    return hits / tries
end

local function mods_text(w)
    return #w.mods .. (#w.mods == 1 and " mod" or " mods")
end

local function regex_gap(hits, rx)
    if hits >= rx.wanted then return nil end
    return "Regex " .. hits .. " of " .. rx.wanted
end

function Recipe.regex_error(cfg)
    return checker(cfg.regex).error
end

function Recipe.matches(w, cfg)
    local rx, check = checker(cfg.regex)
    local hits, excluded = check(w)
    return not rx.error and not excluded and hits >= rx.wanted
end

function Recipe.good(w, cfg)
    if not w.identified or not w.readable or #w.mods < Recipe.goal(cfg.goal).mods then return false end
    return Recipe.banned(w, cfg) == nil and missing(w, cfg) == nil and Recipe.matches(w, cfg)
end

local function miss(why)
    return "aside", nil, why, true
end

function Recipe.judge(w, cfg, stock, chaos_used)
    local goal = Recipe.goal(cfg.goal)
    local rank = RANK[w.rarity]
    if not w.readable then return "wait", nil, "Not readable yet" end
    if not rank then return "aside", nil, "Unique" end
    if not w.identified then
        if w.corrupted then return "aside", nil, "Corrupted, unidentified" end
        return "roll", "wisdom"
    end
    local rx, check = checker(cfg.regex)
    if rx.error then return "aside", nil, "The regex has an error" end
    local hits, excluded = check(w)
    local bad = Recipe.banned(w, cfg) or excluded and { label = "Excluded by the regex" }
    if w.corrupted then
        local gap = bad and bad.label or missing(w, cfg) or regex_gap(hits, rx) or #w.mods < goal.mods and "only " .. mods_text(w)
        if gap then return miss("Corrupted, " .. gap) end
        return "done", nil, "Corrupted"
    end
    if rank == 1 then return "roll", "alch" end
    if rank == 2 then
        if not bad and (stock.alch or 0) == 0 and (stock.regal or 0) > 0 then return "roll", "regal" end
        return "roll", "alch"
    end
    local can_chaos = cfg.chaos and (chaos_used or 0) < cfg.chaos_max
    local gamble = goal.key == "corrupt" and not can_chaos and (cfg.chaos or cfg.blind)
    if gamble then return "roll", #w.mods < MAX_MODS and "exalt" or "vaal" end
    if bad then
        if can_chaos then return "roll", "chaos" end
        return miss(bad.label)
    end
    if #w.mods < goal.mods and #w.mods < MAX_MODS then
        local lost = goal.mods == MAX_MODS and out_of_reach(w, cfg)
        if lost and can_chaos then return "roll", "chaos" end
        if lost then return miss(lost) end
        if goal.mods < MAX_MODS then
            local gap = missing(w, cfg) or regex_gap(hits, rx)
            if gap then return miss(gap) end
            return "done", nil, mods_text(w)
        end
        return "roll", "exalt"
    end
    local low = missing(w, cfg) or regex_gap(hits, rx)
    if low then
        if can_chaos then return "roll", "chaos" end
        return miss(low)
    end
    if goal.key == "corrupt" then return "roll", "vaal" end
    return "done", nil, mods_text(w)
end

function Recipe.estimate(w, cfg, stock, need)
    local status, orb = Recipe.judge(w, cfg, stock, 0)
    if status ~= "roll" then return end
    local goal = Recipe.goal(cfg.goal)
    local mods = #w.mods
    if orb == "wisdom" then
        need.wisdom += 1
        if w.rarity == "normal" or w.rarity == "magic" then orb = "alch" end
    end
    if orb == "alch" then
        need.alch += 1
        mods = 4
    elseif orb == "regal" then
        need.regal += 1
        mods += 1
    elseif orb == "chaos" then
        need.chaos += 1
    end
    if goal.mods == MAX_MODS then need.exalt += math.max(0, MAX_MODS - mods) end
    if goal.key == "corrupt" then need.vaal += 1 end
end

return Recipe
