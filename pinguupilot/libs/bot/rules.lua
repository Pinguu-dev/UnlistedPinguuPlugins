local Items = require("bot.items")
local Rules = {}

Rules.FIELDS = {
    { id = "rarity", label = "Item Rarity", kind = "rarity" },
    { id = "ilvl", label = "Item Level", kind = "number" },
    { id = "stack", label = "Stack Size", kind = "number" },
    { id = "value", label = "Market Value (ex)", kind = "number" },
    { id = "width", label = "Width", kind = "number" },
    { id = "height", label = "Height", kind = "number" },
    { id = "identified", label = "Identified", kind = "bool" },
    { id = "corrupted", label = "Corrupted", kind = "bool" },
    { id = "tier", label = "Waystone Tier", kind = "number" },
    { id = "name", label = "Name contains", kind = "text" },
    { id = "mods", label = "Mod text contains", kind = "text" },
}

Rules.OPS = { ">=", "<=", "==", "!=" }
local RARITY = { normal = 1, magic = 2, rare = 3, unique = 4 }
Rules.RARITY_NAMES = { "normal", "magic", "rare", "unique" }

local field_by_id = {}
for _, f in ipairs(Rules.FIELDS) do field_by_id[f.id] = f end
Rules.field = function(id) return field_by_id[id] end

local function compare(a, op, b)
    if a == nil or b == nil then return false end
    if op == ">=" then return a >= b end
    if op == "<=" then return a <= b end
    if op == "!=" then return a ~= b end
    return a == b
end

local function cond_ok(item, c)
    local f = field_by_id[c.field]
    if not f then return true end
    local v = item[c.field]
    if c.field == "value" and item.row then v = Items.value_ex(item.row) end
    if f.kind == "rarity" then
        return compare(RARITY[tostring(v or "normal"):lower()], c.op, RARITY[tostring(c.value or "normal"):lower()])
    end
    if f.kind == "bool" then
        local want = c.value == true or c.value == "true" or c.value == 1
        local has = v == true
        if c.op == "!=" then return has ~= want end
        return has == want
    end
    if f.kind == "text" then
        local hit = v ~= nil and c.value ~= nil and c.value ~= "" and tostring(v):lower():find(tostring(c.value):lower(), 1, true) ~= nil
        if c.op == "!=" then return not hit end
        return hit
    end
    return compare(tonumber(v), c.op, tonumber(c.value))
end

function Rules.matches(rule, item)
    if rule.enabled == false then return false end
    local classes, bases = rule.classes or {}, rule.bases or {}
    local has_scope = next(classes) ~= nil or next(bases) ~= nil
    if not has_scope and not rule.all and #(rule.conds or {}) == 0 then return false end
    if has_scope and not rule.all then
        local in_scope = (item.class and classes[item.class]) or (item.base and bases[item.base])
        if not in_scope then return false end
    end
    for _, c in ipairs(rule.conds or {}) do
        if not cond_ok(item, c) then return false end
    end
    return true
end

function Rules.first(list, item)
    for i, rule in ipairs(list or {}) do
        if Rules.matches(rule, item) then return rule, i end
    end
    return nil
end

function Rules.decide(set, item)
    if Rules.first(set.ignore, item) then return false, "ignore rule" end
    local rule = Rules.first(set.rules, item)
    if rule then return true, rule end
    return false, nil
end

local function keys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out)
    return out
end

function Rules.describe(rule)
    local parts = {}
    if rule.all then
        parts[#parts + 1] = "All items"
    else
        local cl, bs = keys(rule.classes), keys(rule.bases)
        if #cl > 0 then parts[#parts + 1] = "Classes: " .. table.concat(cl, ", ") end
        if #bs > 0 then parts[#parts + 1] = "Bases: " .. table.concat(bs, ", ") end
        if #parts == 0 then parts[#parts + 1] = "All items" end
    end
    return table.concat(parts, "  |  ")
end

function Rules.describe_conds(rule)
    local parts = {}
    for _, c in ipairs(rule.conds or {}) do
        local f = field_by_id[c.field]
        parts[#parts + 1] = (f and f.label or c.field) .. " " .. tostring(c.op) .. " " .. tostring(c.value)
    end
    return #parts > 0 and table.concat(parts, ", ") or ""
end

function Rules.rule(classes, bases, conds, extra)
    local r = { enabled = true, classes = {}, bases = {}, conds = conds or {} }
    for _, c in ipairs(classes or {}) do r.classes[c] = true end
    for _, b in ipairs(bases or {}) do r.bases[b] = true end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

return Rules
