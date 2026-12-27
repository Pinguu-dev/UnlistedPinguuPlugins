local Goods = {}

local WORDS = { map = true, maps = true, area = true, has = true, ["in"] = true, this = true, your = true, the = true, found = true }
local MAP_FILTERS = {
    { "pack_size", "map_packsize" }, { "monster_effectiveness", "map_magic_monsters" }, { "monster_rarity", "map_rare_monsters" },
    { "item_rarity", "map_iir" }, { "waystone_drop_chance", "map_bonus" },
}
local STEPS = { { keep = 0.9, drop = 0 }, { keep = 0.8, drop = 1 }, { keep = 0.7, drop = 2 } }
local TABLET_USES = 10
local PAIR_MAX = 4

local stat_cache = {}

local function skeleton(text)
    local s = text:lower():gsub("[%+%-]?%d+%.?%d*", "#"):gsub("%+?#%%?", "#"):gsub("[^%a#%s]", " ")
    local out = {}
    for w in s:gmatch("%S+") do
        if not WORDS[w] then out[#out + 1] = w end
    end
    return table.concat(out, " ")
end

local function anchor(text)
    local best = ""
    local s = " " .. text:gsub("[%+%-]?%d+%.?%d*%%?", "\n") .. " "
    s = s:gsub("%f[%a]Map%f[%A]", "\n"):gsub("%f[%a]Area%f[%A]", "\n")
    for part in s:gmatch("[^\n]+") do
        local t = part:match("^%s*(.-)%s*$")
        if #t > #best then best = t end
    end
    return best
end

local function find_stat(text, kind)
    local want = skeleton(text)
    local key = kind .. "|" .. want
    if stat_cache[key] == nil then
        local ok, list = pcall(core.market.stats, anchor(text), 1000)
        if not ok or type(list) ~= "table" then return nil end
        stat_cache[key] = false
        for _, s in ipairs(list) do
            if tostring(s.id):match("^" .. kind .. "%.") and skeleton(s.text) == want then
                stat_cache[key] = s
                break
            end
        end
    end
    return stat_cache[key] or nil
end

local function amount_of(text, pattern)
    local slots = {}
    for token in pattern:gsub("[%+%-]?%d+%.?%d*", "0"):gmatch("[#0]") do slots[#slots + 1] = token == "#" end
    local sum, n, i = 0, 0, 0
    for v in text:gmatch("[%+%-]?%d+%.?%d*") do
        i += 1
        if slots[i] then sum, n = sum + tonumber(v), n + 1 end
    end
    return n > 0 and sum / n or nil
end

local function at_least(v, keep)
    local low = v < 0 and v * (2 - keep) or v * keep
    if v % 1 ~= 0 then return math.floor(low * 10 + 0.5) / 10 end
    return math.floor(low + 0.5)
end

function Goods.sig(row)
    local parts = { tostring(row.id), tostring(row.rarity), tostring(row.unique_name), tostring(row.ilvl), tostring(row.corrupted == true), tostring(row.identified ~= false), tostring(row.quality or 0) }
    for _, m in ipairs(row.mods or {}) do parts[#parts + 1] = tostring(m.id) .. ":" .. table.concat(m.values or {}, ",") end
    return "s" .. core.util.fnv1a(table.concat(parts, "|"))
end

function Goods.sellable(row)
    return (row.max_stack or 1) <= 1 and row.class ~= "QuestItem" and row.class ~= "StackableCurrency" and not row.bound_to_account and not row.bound_to_character and not row.locked_in_place
end

function Goods.name(row)
    return tostring(row.rarity == "unique" and row.unique_name or row.name)
end

function Goods.mods(row)
    local out = {}
    for _, m in ipairs(row.mods or {}) do
        if not m.implicit and not m.enchant then
            for _, line in ipairs(type(m.text) == "table" and m.text or {}) do out[#out + 1] = line end
        end
    end
    return out
end

local function read_stats(row)
    local rolled, base, lost, by_id = {}, {}, 0, {}
    for _, m in ipairs(row.mods or {}) do
        local kind = m.implicit and "implicit" or m.enchant and "enchant" or "explicit"
        local lines = type(m.text) == "table" and m.text or {}
        if #lines == 0 and kind == "explicit" then lost += 1 end
        for _, line in ipairs(lines) do
            local stat, flip = find_stat(line, kind), false
            if not stat and line:find("reduced", 1, true) then
                line = line:gsub("reduced", "increased")
                stat, flip = find_stat(line, kind), true
            end
            if stat then
                local v = amount_of(line, stat.text)
                local known = by_id[stat.id]
                if known then
                    if known.value and v then known.value += flip and -v or v end
                else
                    known = { id = stat.id, value = v and (flip and -v or v), flip = flip }
                    by_id[stat.id] = known
                    local list = kind == "explicit" and rolled or base
                    list[#list + 1] = known
                end
            elseif kind ~= "implicit" then
                lost += 1
            end
        end
    end
    return rolled, base, lost
end

local function filters_of(list, keep)
    local out = {}
    for i, s in ipairs(list) do
        local f = { id = s.id }
        if s.value and s.flip and s.value < 0 then f.max = -at_least(-s.value, keep) elseif s.value then f.min = at_least(s.value, keep) end
        out[i] = f
    end
    return out
end

local function joined(a, b)
    local out = table.clone(a)
    for _, v in ipairs(b) do out[#out + 1] = v end
    return out
end

local function socket_count(row)
    return type(row.sockets) == "table" and #row.sockets or tonumber(row.sockets) or 0
end

local function base_query(row)
    return {
        status = "securable", type = row.name, sort = { key = "price", dir = "asc" },
        filters = {
            trade_filters = { filters = { collapse = { option = "true" } } },
            misc_filters = { filters = {} },
        },
    }
end

local function waystone_plan(row)
    local list, plan = {}, {}
    for _, f in ipairs(MAP_FILTERS) do
        local v = row.properties and row.properties[f[1]] or 0
        if v > 0 then list[#list + 1] = { id = f[2], value = v } end
    end
    table.sort(list, function(a, b) return a.value > b.value end)
    for i, s in ipairs(STEPS) do
        local q, set = base_query(row), {}
        q.filters.misc_filters.filters.corrupted = { option = row.corrupted and "true" or "false" }
        for k = 1, #list - s.drop do set[list[k].id] = { min = math.floor(list[k].value * s.keep) } end
        if next(set) then q.filters.map_filters = { filters = set } end
        plan[i] = { what = "waystones as good as yours", exact = i == 1, all = i == 1, searches = { q } }
        if #list <= s.drop then break end
    end
    return plan
end

function Goods.plan(row)
    if row.identified == false then
        local q = base_query(row)
        q.filters.misc_filters.filters.identified = { option = "false" }
        if row.rarity then q.filters.type_filters = { filters = { rarity = { option = row.rarity } } } end
        return { { what = "unidentified", exact = true, all = true, searches = { q } } }
    end
    if row.class == "Map" then return waystone_plan(row) end

    local unique = row.rarity == "unique"
    local rolled, base, lost = read_stats(row)
    local plan = {}

    local function query(stats, strict)
        local q = base_query(row)
        local misc = q.filters.misc_filters.filters
        misc.corrupted = { option = row.corrupted and "true" or "false" }
        if unique then
            q.name = row.unique_name
        elseif row.rarity and not row.gem_level then
            q.filters.type_filters = { filters = { rarity = { option = row.rarity } } }
        end
        if row.gem_level then misc.gem_level = { min = row.gem_level } end
        if strict then
            local sockets, quality = socket_count(row), row.quality or 0
            if sockets > 0 then
                if row.gem_level then misc.gem_sockets = { min = sockets } else q.filters.equipment_filters = { filters = { rune_sockets = { min = sockets } } } end
            end
            if row.gem_level and quality > 0 then
                q.filters.type_filters = { filters = { quality = { min = quality } } }
            elseif row.rarity == "normal" and row.ilvl then
                q.filters.type_filters.filters.ilvl = { min = row.ilvl }
            end
        end
        if stats then q.stats = { stats } end
        return q
    end
    local function stage(what, searches, exact, all)
        plan[#plan + 1] = { what = what, exact = exact == true, all = exact == true or all == true, searches = searches }
    end

    local n = #rolled
    if n + #base == 0 then
        stage(lost > 0 and "mods not compared" or "same item", { query(nil, true) }, lost == 0)
        if lost == 0 then stage("same base only", { query() }) end
        return plan
    end

    local worn = row.class == "TowerAugmentation" and row.properties and (row.properties.uses_remaining or TABLET_USES) < TABLET_USES
    local every = n == 0 and "same item" or n == 1 and "the same mod" or "all " .. n .. " mods as good"
    if lost > 0 then every = n .. " of " .. n + lost .. " mods compared" end
    stage(every, { query({ type = "and", filters = filters_of(joined(rolled, base), 0.9) }, true) }, lost == 0 and not worn)
    if n > 0 then stage(n == 1 and "a similar mod" or "all " .. n .. " mods, a bit lower", { query({ type = "and", filters = filters_of(rolled, 0.8) }) }, false, true) end
    if n > PAIR_MAX then
        for i = 2, #STEPS do
            local s = STEPS[i]
            stage(n - s.drop .. " of " .. n .. " mods alike", { query({ type = "count", min = n - s.drop, filters = filters_of(rolled, s.keep) }) })
        end
    elseif n > 2 then
        local pairs_of = {}
        for a = 1, n - 1 do
            for b = a + 1, n do pairs_of[#pairs_of + 1] = query({ type = "and", filters = filters_of({ rolled[a], rolled[b] }, 0.8) }) end
        end
        stage("its best 2 of " .. n .. " mods", pairs_of)
    elseif n == 2 then
        stage("its best mod of 2", { query({ type = "and", filters = filters_of({ rolled[1] }, 0.8) }), query({ type = "and", filters = filters_of({ rolled[2] }, 0.8) }) })
    end
    if unique then stage("same unique, mods not compared", { query() }) end
    return plan
end

return Goods
