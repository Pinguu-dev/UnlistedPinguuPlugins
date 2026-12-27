local Rules = require("rules")

local Recipe = {}

local RARITY = { [0] = "Normal", "Magic", "Rare", "Unique" }
local LEVELS = { { 82, "Item level 82 and up" }, { 75, "Item level 75 to 81" }, { 65, "Item level 65 to 74" }, { 45, "Item level 45 to 64" }, { 0, "Below item level 45" } }
local NEEDS = { { 75, "Needs level 75 and up" }, { 60, "Needs level 60 to 74" }, { 40, "Needs level 40 to 59" }, { 1, "Needs level 1 to 39" }, { 0, "No level needed" } }
local WORTH = { { 10, "10 div and more" }, { 1, "1 to 10 div" }, { 0.1, "0.1 to 1 div" }, { 0.01, "Small change" }, { 0, "Little or unknown value" } }

local function band(list, value)
    for i, b in ipairs(list) do
        if value >= b[1] then return i, b[2], i end
    end
    return #list, list[#list][2], #list
end

Recipe.GROUPS = {
    { id = "none", label = "No groups", run = function() return "all", "Everything", 1 end },
    { id = "class", label = "Item class", run = function(it) return it.className, it.className end },
    {
        id = "kind", label = "Category",
        run = function(it)
            local id, name, label = Rules.category_of(it.row)
            return id .. name, label
        end,
    },
    { id = "base", label = "Base type", run = function(it) return it.baseName, it.baseName end },
    { id = "rarity", label = "Rarity", run = function(it) return it.rarity, RARITY[it.rarity], 4 - it.rarity end },
    { id = "value", label = "Value", run = function(it) return band(WORTH, it.divine) end },
    { id = "level", label = "Item level", run = function(it) return band(LEVELS, it.ilvl) end },
    { id = "need", label = "Level needed", run = function(it) return band(NEEDS, it.need) end },
    { id = "size", label = "Size", run = function(it) return it.w * 10 + it.h, it.w .. " x " .. it.h, 100 - it.w * it.h * 10 - it.h end },
}

Recipe.SORTS = {
    { id = "size", label = "Size", run = function(it) return it.w * it.h * 10 + it.h end },
    { id = "value", label = "Value", run = function(it) return it.divine end },
    { id = "rarity", label = "Rarity", run = function(it) return it.rarity end },
    { id = "level", label = "Item level", run = function(it) return it.ilvl end },
    { id = "need", label = "Level needed", run = function(it) return it.need end },
    { id = "quality", label = "Quality", run = function(it) return it.quality end },
    { id = "stack", label = "Stack size", run = function(it) return it.stack end },
    { id = "name", label = "Name", text = true, run = function(it) return it.name end },
}

Recipe.ORDERS = { { id = "auto", label = "Automatic" }, { id = "value", label = "Most valuable" }, { id = "name", label = "A to Z" } }

Recipe.PRESETS = {
    { id = "classes", label = "Item classes", detail = "One block each", icon = "boxes", group = "class", sort = "size", desc = true },
    { id = "treasure", label = "Treasure first", detail = "Best value first", icon = "coins", group = "value", sort = "value", desc = true },
    { id = "crafting", label = "Crafting bases", detail = "Best level first", icon = "hammer", group = "base", sort = "level", desc = true },
    { id = "leveling", label = "Leveling gear", detail = "By level needed", icon = "trending-up", group = "need", sort = "need", desc = false },
    { id = "rarity", label = "Rarity", detail = "Uniques first", icon = "star", group = "rarity", sort = "size", desc = true },
    { id = "tight", label = "Most space", detail = "Tightest fit", icon = "minimize-2", group = "none", sort = "size", desc = true },
}

local OLD = { smart = "classes", category = "classes", rarity = "rarity", compact = "tight" }

local function index(list)
    local out = {}
    for _, e in ipairs(list) do out[e.id] = e end
    return out
end

local groups, sorts, presets = index(Recipe.GROUPS), index(Recipe.SORTS), index(Recipe.PRESETS)

function Recipe.apply(recipe, preset)
    recipe.group, recipe.sort, recipe.desc = preset.group, preset.sort, preset.desc
    recipe.order, recipe.first = "auto", {}
end

function Recipe.from_mode(mode, fill)
    local out = { fill = fill or "col_major" }
    Recipe.apply(out, presets[OLD[mode] or "classes"])
    if mode == "ilvl" or mode == "name" then
        out.group, out.sort, out.desc = "none", mode == "ilvl" and "level" or "name", mode == "ilvl"
    end
    return out
end

function Recipe.is(recipe, preset)
    return recipe.group == preset.group and recipe.sort == preset.sort and recipe.desc == preset.desc
end

function Recipe.needs_value(recipe)
    return recipe.group == "value" or recipe.sort == "value" or recipe.order == "value"
end

function Recipe.sign(recipe)
    return table.concat({ recipe.group, recipe.sort, tostring(recipe.desc), recipe.fill, recipe.order, table.concat(recipe.first, ",") }, "|")
end

function Recipe.arrange(items, recipe, own)
    local group, sort = groups[recipe.group] or groups.class, sorts[recipe.sort] or sorts.size
    local list, by_key = {}, {}
    for _, it in ipairs(items) do
        local mine = own and own(it) or nil
        local key, label, rank
        if mine then
            key, label, rank = "own " .. mine.uid, mine.label, mine.place - 1000
        else
            key, label, rank = group.run(it)
            key = tostring(key)
        end
        local g = by_key[key]
        if not g then
            g = { key = key, label = tostring(label), rank = rank or 0, items = {}, cells = 0, divine = 0, own = mine and mine.uid, rect = mine and mine.rect }
            by_key[key] = g
            list[#list + 1] = g
        end
        g.items[#g.items + 1] = it
        g.cells += it.w * it.h
        g.divine += it.divine
        it.sort = sort.run(it)
    end
    local pinned = {}
    for i, key in ipairs(recipe.first) do pinned[key] = i end
    table.sort(list, function(a, b)
        local pa, pb = pinned[a.key] or math.huge, pinned[b.key] or math.huge
        if pa ~= pb then return pa < pb end
        if recipe.order == "value" and a.divine ~= b.divine then return a.divine > b.divine end
        if a.rank ~= b.rank then return a.rank < b.rank end
        if recipe.order == "auto" and a.cells ~= b.cells then return a.cells > b.cells end
        if a.label ~= b.label then return a.label < b.label end
        return a.key < b.key
    end)
    local desc = recipe.desc
    local function before(a, b)
        if a.group ~= b.group then return a.group < b.group end
        if a.sort ~= b.sort then
            if desc then return a.sort > b.sort end
            return a.sort < b.sort
        end
        local sa, sb = a.w * a.h, b.w * b.h
        if sa ~= sb then return sa > sb end
        if a.h ~= b.h then return a.h > b.h end
        if a.className ~= b.className then return a.className < b.className end
        if a.rarity ~= b.rarity then return a.rarity > b.rarity end
        if a.name ~= b.name then return a.name < b.name end
        if a.ilvl ~= b.ilvl then return a.ilvl > b.ilvl end
        return a.id < b.id
    end
    for i, g in ipairs(list) do
        for _, it in ipairs(g.items) do
            it.group = i
            it.same = table.concat({ it.w, it.h, i, tostring(it.sort), it.className, it.rarity, it.name, it.ilvl }, "|")
        end
        table.sort(g.items, before)
    end
    return list, before
end

function Recipe.move(recipe, list, at, to)
    local keys = {}
    for i, g in ipairs(list) do keys[i] = g.key end
    table.insert(keys, to, table.remove(keys, at))
    recipe.first = keys
end

return Recipe
