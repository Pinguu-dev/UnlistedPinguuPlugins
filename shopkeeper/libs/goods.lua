local Goods = {}

local WORDS = { map = true, maps = true, area = true, has = true, ["in"] = true, this = true, your = true, the = true, found = true }
local MAP_FILTERS = {
    { "pack_size", "map_packsize" }, { "monster_effectiveness", "map_magic_monsters" }, { "monster_rarity", "map_rare_monsters" },
    { "item_rarity", "map_iir" }, { "waystone_drop_chance", "map_bonus" },
}
local STEPS = { { keep = 0.9, drop = 0 }, { keep = 0.8, drop = 1 }, { keep = 0.7, drop = 2 } }
local TABLET_USES = 10

Goods.STEPS = #STEPS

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

local function stat_id(text, kind)
    local want = skeleton(text)
    local key = kind .. "|" .. want
    if stat_cache[key] == nil then
        local ok, list = pcall(core.market.stats, anchor(text), 200)
        if not ok or type(list) ~= "table" then return nil end
        stat_cache[key] = false
        for _, s in ipairs(list) do
            if tostring(s.id):match("^" .. kind .. "%.") and skeleton(s.text) == want then
                stat_cache[key] = s.id
                break
            end
        end
    end
    return stat_cache[key] or nil
end

local function amount_of(text)
    local sum, n = 0, 0
    for v in text:gmatch("%d+%.?%d*") do sum, n = sum + tonumber(v), n + 1 end
    return n > 0 and sum / n or nil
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
        if not m.implicit and not m.enchant then out[#out + 1] = type(m.text) == "table" and table.concat(m.text, " ") or "" end
    end
    return out
end

local function wrap(id, filters)
    return { [id] = { filters = filters } }
end

function Goods.query(row, step, loose)
    local s = STEPS[step]
    local q = {
        status = "securable", type = row.name, sort = { key = "price", dir = "asc" },
        filters = wrap("trade_filters", { collapse = { option = "true" } }),
    }
    local exact = step == 1
    local searched = "same item"
    if row.identified == false then
        q.filters.misc_filters = { filters = { identified = { option = "false" } } }
        return q, exact, "unidentified", true
    end
    q.filters.misc_filters = { filters = { corrupted = { option = row.corrupted and "true" or "false" } } }
    if row.rarity == "unique" then
        if loose then q.term = row.unique_name else q.name = row.unique_name end
        return q, false, "same unique", true
    end
    if row.class == "Map" then
        local list = {}
        for _, f in ipairs(MAP_FILTERS) do
            local v = row.properties and row.properties[f[1]] or 0
            if v > 0 then list[#list + 1] = { id = f[2], value = v } end
        end
        table.sort(list, function(a, b) return a.value > b.value end)
        local set = {}
        for i = 1, #list - s.drop do set[list[i].id] = { min = math.floor(list[i].value * s.keep) } end
        if next(set) then q.filters.map_filters = { filters = set } end
        return q, exact, "waystones as good as yours", #list <= s.drop
    end
    local texts = Goods.mods(row)
    if #texts == 0 then
        if row.ilvl and row.rarity == "normal" then exact = false end
        return q, exact, searched, true
    end
    local filters, lost = {}, 0
    for _, text in ipairs(texts) do
        local id, flip = stat_id(text, "explicit"), false
        if not id and text:find("reduced", 1, true) then id, flip = stat_id((text:gsub("reduced", "increased")), "explicit"), true end
        local v = amount_of(text)
        if id then
            filters[#filters + 1] = { id = id, min = v and not flip and math.floor(v * s.keep) or nil, max = v and flip and -math.floor(v * s.keep) or nil }
        else
            lost += 1
        end
    end
    if #filters == 0 then return q, false, "same type only", true end
    if s.drop == 0 or #filters <= s.drop then
        q.stats = { { type = "and", filters = filters } }
    else
        q.stats = { { type = "count", min = #filters - s.drop, filters = filters } }
    end
    local worn = row.class == "TowerAugmentation" and row.properties and (row.properties.uses_remaining or TABLET_USES) < TABLET_USES
    return q, exact and lost == 0 and not worn, exact and "all mods as good as yours" or "similar mods", #filters <= s.drop
end

return Goods
