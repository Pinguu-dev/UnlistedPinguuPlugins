local M = require("model")
local E = require("engine")

local R = {}

R.SECTIONS = { "stats", "problems", "items", "skills", "passives", "upgrades" }

local STATS = {
    { "life", "Life" }, { "es", "Energy shield" }, { "mana", "Mana" }, { "armour", "Armour" }, { "evasion", "Evasion" }, { "block", "Block %" },
    { "spirit", "Spirit" }, { "str", "Strength" }, { "dex", "Dexterity" }, { "int", "Intelligence" }, { "move_speed", "Movement speed multiplier" },
    { "life_regen", "Life regeneration" }, { "ehp", "Effective hit pool (PoB)" }, { "max_hit_phys", "Largest physical hit survived" },
    { "max_hit_fire", "Largest fire hit survived" }, { "max_hit_cold", "Largest cold hit survived" }, { "max_hit_lightning", "Largest lightning hit survived" },
    { "max_hit_chaos", "Largest chaos hit survived" }, { "dps", "DPS of the main skill (PoB)" }, { "hit_avg", "Average hit" }, { "crit_chance", "Critical chance %" },
    { "speed", "Casts or attacks per second" },
}
R.STATS = STATS
local RES = { "fire", "cold", "lightning", "chaos" }
local QUALITY_CLASS = {
    Helmet = true, ["Body Armour"] = true, Gloves = true, Boots = true, Shield = true, Buckler = true, Focus = true, Wand = true, Sceptre = true, Staff = true,
    Warstaff = true, Bow = true, Crossbow = true, Spear = true, Dagger = true, Claw = true, Flail = true, ["One Hand Sword"] = true, ["Two Hand Sword"] = true,
    ["One Hand Axe"] = true, ["Two Hand Axe"] = true, ["One Hand Mace"] = true, ["Two Hand Mace"] = true,
}

function R.num(v)
    if type(v) ~= "number" then return tostring(v or "-") end
    if math.abs(v) >= 1000 then
        local s = tostring(math.floor(v + 0.5))
        while true do
            local t, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
            s = t
            if k == 0 then return s end
        end
    end
    if v == math.floor(v) then return tostring(math.floor(v)) end
    return string.format("%.2f", v)
end

function R.pct(v)
    v = v or 0
    if math.abs(v) < 0.05 then return "0%" end
    return string.format("%+.1f%%", v)
end

local function cap(t)
    return t:sub(1, 1):upper() .. t:sub(2)
end

function R.problems()
    local s = M.state
    local out = {}
    local function put(level, title, text) out[#out + 1] = { level = level, title = title, text = text } end
    local sum = s.sum
    if not sum then return out end
    local st = sum.stats
    local p = s.points
    if p and (p.left or 0) > 0 then put("error", p.left .. " passive points unspent", "Spend them first, they cost nothing.") end
    if p and (p.ascendancy_total or 0) > (p.ascendancy_used or 0) then
        put("error", (p.ascendancy_total - p.ascendancy_used) .. " ascendancy points unspent", "Spend them on your ascendancy tree.")
    end
    if s.res_off then
        put("error", "Resistances do not match the game", "Path of Building and your character sheet disagree. Do not trust the resistance and survival numbers below.")
    end
    local spare = {}
    for _, r in ipairs(RES) do
        local have, over, total = st[r .. "_res"] or 0, st[r .. "_res_over"] or 0, st[r .. "_res_total"] or 0
        if have < 75 then
            put(have < 50 and "error" or "warning", cap(r) .. " resistance " .. have .. "%", "The normal cap is 75%. Reach it before you add damage.")
        elseif over >= 25 then
            spare[#spare + 1] = cap(r) .. " +" .. math.floor(over) .. "%"
        end
        if total < 0 then put("error", cap(r) .. " resistance is negative", "You take extra damage of this type.") end
    end
    if spare[1] then
        put("warning", "Resistance far over the cap", table.concat(spare, ", ") .. " over the cap. These suffixes can become other stats. Maps and curses that lower resistance use up part of it.")
    end
    local hits, low, high = {}, nil, nil
    for _, t in ipairs({ "phys", "fire", "cold", "lightning", "chaos" }) do
        local v = st["max_hit_" .. t]
        if v then
            hits[t] = v
            if not low or v < hits[low] then low = t end
            if not high or v > hits[high] then high = t end
        end
    end
    if low and hits[low] * 2 < hits[high] then
        put("error", "Weak spot: " .. (low == "phys" and "physical" or low) .. " hits", "You survive " .. R.num(hits[low]) .. " in one hit, but " .. R.num(hits[high]) .. " of " .. (high == "phys" and "physical" or high) .. ".")
    end
    for _, a in ipairs({ { "str", "Strength" }, { "dex", "Dexterity" }, { "int", "Intelligence" } }) do
        local have, need = M.value(a[1]), st["req_" .. a[1]]
        if have and need and have < need then put("error", a[2] .. " too low", "You have " .. have .. ", your gear and gems need " .. need .. ".") end
    end
    local spirit = s.vitals and s.vitals.spirit
    if spirit and spirit.max - (spirit.reserved or 0) >= 30 then
        put("warning", (spirit.max - spirit.reserved) .. " spirit unused", "Enough for another persistent skill or a stronger support.")
    end
    for _, slot in ipairs(M.SLOTS) do
        local row = M.worn(slot.key)
        if not row then
            local two = slot.key:sub(1, 7) == "offhand" and M.worn(slot.key == "offhand1" and "weapon1" or "weapon2")
            if not slot.swap and not two then put("error", slot.label .. " is empty", "Any item here is an upgrade.") end
        else
            if QUALITY_CLASS[tostring(row.class)] and (row.quality or 0) < 20 and not row.corrupted and not row.mirrored then
                put("info", slot.label .. ": quality " .. (row.quality or 0) .. "%", "Raise it to 20%.")
            end
            local filled = #(s.runes[slot.pob] or {})
            if (row.sockets or 0) > filled then put("info", slot.label .. ": empty socket", (row.sockets - filled) .. " of " .. row.sockets .. " sockets hold no rune.") end
            if row.rarity == "rare" and not row.corrupted and not row.mirrored then
                local n = { prefix = 0, suffix = 0 }
                for _, m in ipairs(row.mods or {}) do
                    if n[m.kind] then n[m.kind] = n[m.kind] + 1 end
                end
                if n.prefix < 3 or n.suffix < 3 then
                    put("info", slot.label .. ": open mod slot", (3 - math.min(3, n.prefix)) .. " prefix and " .. (3 - math.min(3, n.suffix)) .. " suffix free. Crafting can add a mod.")
                end
            elseif row.rarity == "normal" or row.rarity == "magic" then
                put("warning", slot.label .. " is only " .. row.rarity, "A rare or unique item is stronger.")
            end
        end
    end
    local rank = { error = 1, warning = 2, info = 3 }
    for i, q in ipairs(out) do q.i = i end
    table.sort(out, function(a, b)
        if rank[a.level] ~= rank[b.level] then return rank[a.level] < rank[b.level] end
        return a.i < b.i
    end)
    return out
end

function R.silent_mods()
    local out = {}
    for _, slot in ipairs(M.SLOTS) do
        local row, worn = M.worn(slot.key), E.worn[slot.key]
        for i, m in ipairs(row and worn and row.mods or {}) do
            local g = worn[i]
            local text = M.mod_text(m):lower()
            if g and math.abs(g.dps) < 0.05 and math.abs(g.ehp) < 0.05 and (text:find("damage", 1, true) or text:find("critical", 1, true) or text:find("speed", 1, true)) and not text:find("movement", 1, true) then
                out[#out + 1] = slot.label .. ": " .. M.mod_text(m)
            end
        end
    end
    return out
end

local write = {}

function write.stats(put)
    local s = M.state
    put("## Stats")
    for _, d in ipairs(STATS) do
        local v = M.value(d[1])
        if v and v ~= 0 then put("- " .. d[2] .. ": " .. R.num(v)) end
    end
    local st = s.sum.stats
    for _, r in ipairs(RES) do
        put("- " .. cap(r) .. " resistance: " .. R.num(st[r .. "_res"]) .. "% (" .. R.num(st[r .. "_res_over"]) .. "% over the cap)")
    end
    local spirit = s.vitals and s.vitals.spirit
    if spirit then put("- Spirit reserved: " .. R.num(spirit.reserved) .. " of " .. R.num(spirit.max)) end
end

function write.problems(put)
    put("## Problems found automatically")
    local list = R.problems()
    if #list == 0 then put("- none") end
    for _, q in ipairs(list) do put("- [" .. q.level .. "] " .. q.title .. ": " .. q.text) end
end

local function item_lines(put, title, row, runes, worn, tiers)
    local facts = { tostring(row.rarity), tostring(row.class_name or row.class), "item level " .. tostring(row.ilvl) }
    if (row.quality or 0) ~= 0 then facts[#facts + 1] = "quality " .. row.quality .. "%" end
    if (row.sockets or 0) > 0 then facts[#facts + 1] = row.sockets .. " sockets" end
    if row.corrupted then facts[#facts + 1] = "corrupted" end
    put("### " .. title .. ": " .. M.title(row))
    put(table.concat(facts, ", "))
    if runes and runes[1] then put("Runes: " .. table.concat(runes, ", ")) end
    for i, m in ipairs(row.mods or {}) do
        local line = "- " .. i .. ". [" .. (m.implicit and "implicit" or m.enchant and "enchant" or tostring(m.kind)) .. "] " .. M.mod_text(m)
        local t = tiers and tiers[i]
        if t then line = line .. " (tier " .. t[1] .. (t[2] and " of " .. t[2] or "") .. ")" end
        local g = worn and worn[i]
        if g then line = line .. " -> worth DPS " .. R.pct(g.dps) .. ", EHP " .. R.pct(g.ehp) end
        put(line)
    end
end

function write.items(put)
    local s = M.state
    put("## Items")
    for _, slot in ipairs(M.SLOTS) do
        local row = M.worn(slot.key)
        if row then item_lines(put, slot.label, row, s.runes[slot.pob], E.worn[slot.key], s.tiers[slot.key]) end
    end
    for _, row in ipairs(s.extra) do item_lines(put, "Flask or charm", row) end
    for _, j in ipairs(s.jewels) do item_lines(put, "Jewel in the tree", j.item) end
end

function write.skills(put)
    put("## Skills")
    put("Gem levels include bonuses from gear and passives. Gem quality cannot be read.")
    for _, g in ipairs(M.state.groups) do
        put("- " .. g.name .. " (level " .. g.level .. ")" .. (g.supports[1] and ", supports: " .. table.concat(g.supports, ", ") or ", no supports"))
    end
end

function write.passives(put)
    local s = M.state
    put("## Passive tree")
    local p = s.points
    if p then put("Points used " .. p.used .. " of " .. p.total .. ", ascendancy " .. p.ascendancy_used .. " of " .. p.ascendancy_total) end
    for _, n in ipairs(s.nodes) do put("- [" .. n.kind .. "] " .. n.name .. ": " .. table.concat(n.stats, "; ")) end
    put("### " .. (s.small_count or 0) .. " small passives, added up")
    for _, l in ipairs(s.small) do put("- " .. l.count .. "x " .. l.text) end
end

function write.upgrades(put, focus)
    put("## Calculated upgrades")
    local any = false
    if #E.wishes > 0 then
        any = true
        put("### Best mods to look for (one average top-tier roll on the worn rare item)")
        put("A mod of the same group is replaced. Otherwise it is added on top: an item holds 3 prefixes and 3 suffixes, so a full item must lose another one of that type.")
        for i, g in ipairs(E.sorted("wishes", focus)) do
            if i > 30 then break end
            put("- " .. g.slot .. ", " .. g.kind .. ": " .. g.text .. (g.replaces and " instead of " .. g.replaces or "") .. " -> DPS " .. R.pct(g.dps) .. ", EHP " .. R.pct(g.ehp) .. " (id " .. g.id .. ")")
        end
    end
    if #E.tree > 0 then
        any = true
        put("### Best passives within reach (best value per point first)")
        for i, g in ipairs(E.sorted("tree", focus)) do
            if i > 25 then break end
            local info = M.node(g.id)
            put("- " .. g.name .. " (" .. g.kind .. ", " .. g.cost .. " points) -> DPS " .. R.pct(g.dps) .. ", EHP " .. R.pct(g.ehp) .. ": " .. table.concat(info and M.list(info.stats) or {}, "; "))
        end
    end
    for _, kind in ipairs({ "owned", "market" }) do
        local n = 0
        for _, g in ipairs(E.sorted(kind, focus)) do
            if E.score(g, focus) <= 0.5 or n >= 12 then break end
            if n == 0 then put(kind == "owned" and "### Better items the player already owns" or "### Better items in the open trade search") put("Runes in tested items are not counted, so items with runes are a little better than shown.") end
            n = n + 1
            any = true
            local mods = {}
            for _, m in ipairs(g.row.mods or {}) do mods[#mods + 1] = M.mod_text(m) end
            put("- " .. M.title(g.row) .. " in " .. tostring(g.slot) .. " (" .. g.where .. (g.price and ", " .. g.price or "") .. (g.ok == false and ", requirements not met" or "") .. ") -> DPS " .. R.pct(g.dps) .. ", EHP " .. R.pct(g.ehp) .. ": " .. table.concat(mods, "; "))
        end
        if n == 0 and E.hash[kind] then
            any = true
            put("- " .. (kind == "owned" and "None of the tested own items" or "None of the trade results") .. " beats the worn gear.")
        end
    end
    if not any then put("- nothing calculated yet") end
end

function R.section(name, focus)
    if not M.ready() then return nil, M.state.sum_error or "the build is still being read, try again" end
    if not write[name] then return nil, "unknown section: " .. table.concat(R.SECTIONS, ", ") end
    local out = {}
    write[name](function(line) out[#out + 1] = line end, focus)
    return table.concat(out, "\n")
end

function R.head()
    local s = M.state
    local class = s.class or {}
    local out = {
        "# Path of Exile 2 build",
        "- Class: " .. tostring(class.class or s.sum.class) .. ", ascendancy: " .. tostring(class.ascendancy_name or class.ascendancy or "see the ascendancy passives"),
        "- Level: " .. tostring(s.sum.level),
        "- Main skill used for DPS: " .. tostring(s.sum.main_skill),
        "- League: " .. tostring(M.call(core.economy.get_character_league) or "unknown"),
    }
    out[#out + 1] = "\n## How far to trust the numbers"
    out[#out + 1] = "Life, energy shield, resistances and attributes come from the game. DPS, EHP and all percentages come from Path of Building and are estimates: use them to compare options, not as real damage."
    local silent = R.silent_mods()
    if silent[1] then
        out[#out + 1] = "Path of Building gives these worn mods no effect. It may not support them with this skill, so do not call them useless without checking: " .. table.concat(silent, "; ")
    end
    for _, w in ipairs(s.warnings) do
        if tostring(w):find("not in tree", 1, true) or tostring(w):find("unknown to this PoB", 1, true) then out[#out + 1] = "- " .. tostring(w) end
    end
    return table.concat(out, "\n")
end

function R.build(focus)
    if not M.ready() then return nil, M.state.sum_error or "the build is still being read, try again" end
    local parts = { R.head() }
    for _, name in ipairs(R.SECTIONS) do parts[#parts + 1] = R.section(name, focus) end
    return table.concat(parts, "\n\n")
end

function R.prompt(questions, budget, focus)
    local body, why = R.build(focus)
    if not body then return nil, why end
    local out = {
        "You are an expert Path of Exile 2 build planner. Below is my real character, read from the game.",
        "Base your answer on this data. Name concrete mods, items, gems and passives, put the most valuable change first, and say what each change costs me. If the game patch may have changed something you rely on, look it up or say that you are not sure.",
    }
    out[#out + 1] = "\n# My questions"
    for _, q in ipairs(questions) do out[#out + 1] = "- " .. q end
    if budget and budget ~= "" then out[#out + 1] = "- My budget: " .. budget end
    out[#out + 1] = ""
    out[#out + 1] = body
    return table.concat(out, "\n")
end

return R
