local Rules = require("rules")

local Groups = { list = {} }

local function class(...)
    local want = {}
    for _, c in ipairs({ ... }) do want[c] = true end
    return function(r) return want[r.class] == true end
end

local function socketable(r)
    return r.id:find("/SoulCores/", 1, true) ~= nil
end

local function has(r, ...)
    for _, part in ipairs({ ... }) do
        if r.id:find(part, 1, true) then return true end
    end
    return false
end

local function is_rune(r)
    return socketable(r) and has(r, "/SoulCores/Rune", "/SoulCores/Emergent")
end

local function is_idol(r)
    return socketable(r) and has(r, "/SoulCores/Talisman", "/SoulCores/Idol", "/SoulCores/Carved")
end

Groups.KINDS = {
    { id = "omen", label = "Omens", match = class("Omen") },
    { id = "rune", label = "Runes", match = is_rune },
    { id = "core", label = "Soul Cores", match = function(r) return socketable(r) and not is_rune(r) and not is_idol(r) end },
    { id = "idol", label = "Idols", match = is_idol },
}

local SHORT = { delirium = "Emotions", breach = "Breach", key = "Fragments", flask = "Flasks", accessory = false, gear = false, any = false, rune = false, ritual = false }
for _, c in ipairs(Rules.CATEGORIES) do
    if SHORT[c.id] ~= false then
        Groups.KINDS[#Groups.KINDS + 1] = { id = c.id, label = SHORT[c.id] or c.label, match = c.match }
    end
end
for _, k in ipairs({
    { "ring", "Rings", "Ring" }, { "amulet", "Amulets", "Amulet" }, { "belt", "Belts", "Belt" }, { "helmet", "Helmets", "Helmet" },
    { "body", "Body Armours", "Body Armour" }, { "gloves", "Gloves", "Gloves" }, { "boots", "Boots", "Boots" },
}) do
    Groups.KINDS[#Groups.KINDS + 1] = { id = k[1], label = k[2], match = class(k[3]) }
end

local by_id = {}
for _, k in ipairs(Groups.KINDS) do by_id[k.id] = k end

function Groups.kind(id)
    return by_id[id]
end

local function words_match(words, row)
    local name = (tostring(row.name) .. " " .. tostring(row.unique_name or "") .. " " .. tostring(row.class_name or row.class) .. " " .. tostring(row.rarity or "")):lower()
    for part in words:lower():gmatch("[^,]+") do
        local all, any = true, false
        for word in part:gmatch("%S+") do
            any = true
            if not name:find(word, 1, true) then
                all = false
                break
            end
        end
        if any and all then return true end
    end
    return false
end

function Groups.matches(g, row)
    local text = g.words:find("[^%s,]") ~= nil
    if #g.kinds == 0 and not text then return false end
    if #g.kinds > 0 then
        local hit = false
        for _, id in ipairs(g.kinds) do
            local k = by_id[id]
            if k and k.match(row) then
                hit = true
                break
            end
        end
        if not hit then return false end
    end
    return not text or words_match(g.words, row)
end

function Groups.find(row)
    for i, g in ipairs(Groups.list) do
        if Groups.matches(g, row) then return g, i end
    end
    return nil
end

function Groups.tab(g, tabs)
    if not g.tab then return nil end
    local named = nil
    for _, t in ipairs(tabs) do
        if t.name == g.tab and not t.remove_only then
            if t.record == g.record then return t end
            named = named or t
        end
    end
    return named
end

function Groups.label(g)
    if g.name ~= "" then return g.name end
    local names = {}
    for _, id in ipairs(g.kinds) do names[#names + 1] = by_id[id] and by_id[id].label or nil end
    if #names > 0 then return table.concat(names, ", ") end
    return g.words ~= "" and g.words or "New group"
end

function Groups.sign()
    local out = {}
    for _, g in ipairs(Groups.list) do
        local r = g.rect
        out[#out + 1] = table.concat({ g.uid, g.name, table.concat(g.kinds, "+"), g.words, g.tab or "", g.record or "", r and table.concat({ r.x, r.y, r.w, r.h }, ",") or "" }, ":")
    end
    return table.concat(out, ";")
end

function Groups.overlap(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

return Groups
