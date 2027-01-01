local Match = {}

local CATEGORY = {
    Ring = "accessory.ring", Amulet = "accessory.amulet", Belt = "accessory.belt", ["Body Armour"] = "armour.chest", Helmet = "armour.helmet", Gloves = "armour.gloves", Boots = "armour.boots",
    Shield = "armour.shield", TowerShield = "armour.towershield", CrestShield = "armour.crestshield", Buckler = "armour.buckler", Focus = "armour.focus", Quiver = "armour.quiver", Bow = "weapon.bow", Crossbow = "weapon.crossbow",
    Staff = "weapon.staff", Warstaff = "weapon.warstaff", Wand = "weapon.wand", Sceptre = "weapon.sceptre", Spear = "weapon.spear", Flail = "weapon.flail", Claw = "weapon.claw", Dagger = "weapon.dagger",
    ["One Hand Mace"] = "weapon.onemace", ["Two Hand Mace"] = "weapon.twomace", ["One Hand Sword"] = "weapon.onesword", ["Two Hand Sword"] = "weapon.twosword", ["One Hand Axe"] = "weapon.oneaxe",
    ["Two Hand Axe"] = "weapon.twoaxe", Talisman = "weapon.talisman", Jewel = "jewel", LifeFlask = "flask.life", ManaFlask = "flask.mana",
}
local KINDS = { "explicit", "desecrated", "fractured", "crafted" }
local KEEP = { [0] = 0.92, 0.9, 0.87, 0.84, 0.8, 0.75 }
local UNIQUE_KEEP = { [0] = 0.85, 0.85, 0.8, 0.8, 0.75 }
local LEVELS_MAX = 5
local SEARCH_MAX, COMBO_MAX = 8, 4
local MINOR = 1
local FULL_QUALITY = 1.2

local WEIGHTS = {
    { "limit for", 6 }, { "to level of all", 6 }, { "more spell damage", 5 }, { "as extra", 4 }, { "additional projectile", 5 }, { "cast speed", 4 }, { "movement speed", 4 }, { "to maximum quality", 4 },
    { "allocates", 4 }, { "spirit", 4 }, { "critical", 3 }, { "cooldown recovery", 3.5 }, { "attack speed", 4 }, { "rarity of items", 3 }, { "increased maximum mana", 3 }, { "increased maximum life", 4 },
    { "increased maximum energy shield", 4 }, { "to maximum life", 3 }, { "to maximum energy shield", 3 }, { "cannot be", 3 }, { "effect duration", 2 }, { "mana cost efficiency", 3 },
    { "mana regeneration", 2 }, { "to maximum mana", 2 }, { "spell damage", 3 }, { "projectile", 2 }, { "penetrat", 4 }, { "all attributes", 2 }, { "accuracy", 0.5 }, { "stun", 0.4 }, { "light radius", 0.1 },
    { "attribute requirements", 0.2 }, { "life regeneration", 0.6 }, { "thorns", 0.3 }, { "gold found", 0.5 }, { "to strength", 0.9 }, { "to dexterity", 0.9 }, { "to intelligence", 0.9 }, { "freeze", 0.7 },
    { "ignite", 0.7 }, { "shock", 0.8 }, { "armour", 0.7 }, { "evasion", 0.7 },
}
local DEFENCES = {
    { id = "es", column = "EnergyShield", word = "energy shield", label = "Energy Shield" }, { id = "ev", column = "Evasion", word = "evasion", label = "Evasion" }, { id = "ar", column = "Armour", word = "armour", label = "Armour" },
}
local GEM = {
    { key = "gem_level", group = "misc_filters", label = " gem level", weight = 5 }, { key = "gem_sockets", group = "misc_filters", label = " support sockets", weight = 4 }, { key = "quality", group = "type_filters", label = "% quality", weight = 2 },
}
local ARMOUR = { ["Body Armour"] = true, Helmet = true, Gloves = true, Boots = true, Shield = true, TowerShield = true, CrestShield = true, Buckler = true, Focus = true }
local MARTIAL = {
    Bow = true, Crossbow = true, Warstaff = true, Spear = true, Flail = true, Claw = true, Dagger = true, Talisman = true, ["One Hand Mace"] = true, ["Two Hand Mace"] = true, ["One Hand Sword"] = true,
    ["Two Hand Sword"] = true, ["One Hand Axe"] = true, ["Two Hand Axe"] = true,
}

local stat_lists, bases, weights = {}, {}, {}

function Match.skeleton(text)
    local s = text:lower():gsub("%(local%)", ""):gsub("[%+%-]?%d+%.?%d*", "#"):gsub("%+#", "#"):gsub("[^%a#%%%s]", " ")
    return (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function flipped(text)
    if text:find("reduced", 1, true) then return (text:gsub("reduced", "increased")), true end
    return text, false
end

local function value_of(text)
    local sum, n = 0, 0
    for v in text:gmatch("[%+%-]?%d+%.?%d*") do sum, n = sum + tonumber(v), n + 1 end
    return n > 0 and sum / n or nil
end

local function anchor(text)
    local best = ""
    for part in (" " .. text:gsub("[%+%-]?%d+%.?%d*%%?", "\n") .. " "):gmatch("[^\n]+") do
        local t = part:match("^%s*(.-)%s*$")
        if #t > #best then best = t end
    end
    return best
end

local function ids_of(line)
    local want = Match.skeleton((flipped(line)))
    if not stat_lists[want] then
        local ok, list = pcall(core.market.stats, anchor((flipped(line))), 1000)
        if not ok or type(list) ~= "table" then return {} end
        local ids = {}
        for _, s in ipairs(list) do
            if table.find(KINDS, tostring(s.id):match("^(%a+)%.")) and Match.skeleton(s.text) == want then ids[#ids + 1] = s.id end
        end
        stat_lists[want] = ids
    end
    return stat_lists[want]
end

local function base_of(id)
    if bases[id] == nil then
        local ok, rows = pcall(core.data.sql, "SELECT a.Armour, a.Evasion, a.EnergyShield FROM gd_ArmourTypes a JOIN gd_BaseItemTypes b ON a.BaseItemType = b._row WHERE b.Id = ?", id)
        local armour = ok and type(rows) == "table" and rows[1] or nil
        local good, arms = pcall(core.data.sql, "SELECT a.DamageMin, a.DamageMax, a.Speed FROM gd_WeaponTypes a JOIN gd_BaseItemTypes b ON a.BaseItemType = b._row WHERE b.Id = ?", id)
        bases[id] = { armour = armour, weapon = good and type(arms) == "table" and arms[1] or nil }
    end
    return bases[id]
end

local function weight_of(key)
    if not weights[key] then
        local best = 1.5
        for _, w in ipairs(WEIGHTS) do
            if key:find(w[1], 1, true) then
                best = w[2]
                break
            end
        end
        weights[key] = best
    end
    return weights[key]
end

local function resistance(key, v)
    if key:find("maximum", 1, true) or not key:find("^#%% to .*resistances?$") then return nil end
    local elements = key:find("all elemental", 1, true) and 3 or 0
    for _, e in ipairs({ "fire", "cold", "lightning" }) do
        if key:find(e, 1, true) then elements += 1 end
    end
    local chaos = key:find("chaos", 1, true) and v or 0
    if elements == 0 and chaos == 0 then return nil end
    return elements * v, chaos
end

local function defence(key)
    local grown = key:match("^#%% increased ([%a ]+)$")
    local plain = key:match("^# to maximum ([%a ]+)$") or key:match("^# to ([%a ]+)$") or key:match("^# ([%a ]+)$")
    local words = (grown or plain or ""):gsub(" rating", ""):gsub(" and ", " "):gsub("%s+", " ")
    local rest, hit = words, {}
    for _, d in ipairs(DEFENCES) do
        local n
        rest, n = rest:gsub(d.word, "")
        if n > 0 then hit[#hit + 1] = d.id end
    end
    if #hit == 0 or rest:find("%a") then return nil end
    return hit, grown ~= nil
end

local function damage(key)
    if key == "#% increased physical damage" then return "grow" end
    if key == "#% increased attack speed" then return "speed" end
    local kind = key:match("^adds # to # (%a+) damage$")
    if kind == "physical" then return "physical" end
    return (kind == "fire" or kind == "cold" or kind == "lightning" or kind == "chaos") and "element" or nil
end

local function number(v)
    v = math.abs(v)
    return v % 1 < 0.05 and string.format("%.0f", v) or string.format("%.1f", v)
end

function Match.traits(row)
    local out, at = {}, {}
    local function add(key, value, make)
        local t = at[key]
        if not t then
            t = make()
            t.key, t.value = key, value
            at[key] = t
            out[#out + 1] = t
        elseif t.value and value then
            t.value += value
            t.summed = true
        end
        return t
    end
    if row.class == "Active Skill Gem" then
        local has = { gem_level = tonumber(row.gem_level), gem_sockets = type(row.sockets) == "table" and #row.sockets or tonumber(row.sockets), quality = tonumber(row.quality) }
        for _, g in ipairs(GEM) do
            local v = has[g.key]
            if v and v > 0 then add(g.key, v, function() return { text = number(v) .. g.label, filter = g.key, group = g.group, exact = true, weight = g.weight } end) end
        end
        return out, at
    end
    local base = (ARMOUR[row.class] or MARTIAL[row.class]) and base_of(row.id) or nil
    local armour, weapon = base and ARMOUR[row.class] and base.armour, base and MARTIAL[row.class] and base.weapon
    local flat, grow = { es = 0, ev = 0, ar = 0 }, { es = 0, ev = 0, ar = 0 }
    local hits = { physical = 0, element = 0, grow = 0, speed = 0 }
    for _, m in ipairs(type(row.mods) == "table" and row.mods or {}) do
        if not m.implicit and not m.enchant then
            local lines = type(m.text) == "table" and m.text or {}
            if #lines == 0 and m.id then
                local values = m.values or {}
                add("roll " .. tostring(m.id) .. " " .. tostring(values[1]), values[2], function()
                    local kind = tostring(m.group or m.id)
                    local text = kind:find("Affinity", 1, true) and "Special affinity (" .. (tostring(m.id):match("Jewel(%a+)Affinity") or "?"):lower() .. ")" or kind:find("SkillLevel", 1, true) and "Level bonus for its special skill" or "Special roll"
                    return { text = text, ids = {}, weight = 5, secret = true }
                end)
            end
            for _, line in ipairs(lines) do
                local text, flip = flipped(line)
                local key, v = Match.skeleton(text), value_of(line)
                if v and flip then v = -v end
                local elements, chaos = nil, nil
                if v then elements, chaos = resistance(key, v) end
                local kinds, percent = nil, nil
                if armour and v and not elements then kinds, percent = defence(key) end
                local hit = weapon and v and damage(key)
                if kinds then
                    for _, k in ipairs(kinds) do
                        local into = percent and grow or flat
                        into[k] += v
                    end
                elseif hit then
                    hits[hit] += v
                elseif elements then
                    if elements ~= 0 then add("elemental", elements, function() return { label = "% total Elemental Resistance", ids = { "pseudo.pseudo_total_elemental_resistance" }, weight = 3 } end) end
                    if chaos ~= 0 then add("chaos", chaos, function() return { label = "% total Chaos Resistance", ids = { "pseudo.pseudo_total_chaos_resistance" }, weight = 2 } end) end
                else
                    add(key, v, function() return { text = line, flip = flip, weight = weight_of(key), line = line } end)
                end
            end
        end
    end
    if armour then
        for _, d in ipairs(DEFENCES) do
            local from = tonumber(armour[d.column]) or 0
            if from > 0 then
                local total = math.floor((from + flat[d.id]) * (1 + grow[d.id] / 100) * FULL_QUALITY + 0.5)
                add(d.id, total, function() return { label = " " .. d.label .. " in total", filter = d.id, weight = d.id == "es" and 4 or 3 } end)
            end
        end
    end
    if weapon then
        local physical = ((tonumber(weapon.DamageMin) + tonumber(weapon.DamageMax)) / 2 + hits.physical) * (1 + hits.grow / 100) * FULL_QUALITY
        local dps = (physical + hits.element) * 1000 / math.max(1, tonumber(weapon.Speed) or 1000) * (1 + hits.speed / 100)
        add("dps", math.floor(dps + 0.5), function() return { label = " damage per second", filter = "dps", weight = 6 } end)
    end
    for _, t in ipairs(out) do
        if t.label then
            t.text = (t.label:sub(1, 1) == "%" and "+" or "") .. number(t.value) .. t.label
        elseif t.summed then
            t.text = t.key:gsub("#", number(t.value), 1)
        end
    end
    return out, at
end

function Match.compare(mine, theirs, keep)
    local list = type(mine.list) == "table" and mine.list or Match.traits(mine)
    local row = mine.row or mine
    local others, theirs_at = Match.traits(theirs)
    local rows, sum, weight, taken, met = {}, 0, 0, {}, {}
    for i, m in ipairs(list) do
        local t = theirs_at[m.key]
        local score = 0
        if t then
            taken[t.key] = true
            if not m.value or m.value == 0 then
                score = 1
            elseif t.value and (t.value > 0) == (m.value > 0) then
                score = math.min(1, math.abs(t.value) / math.abs(m.value))
            end
        end
        rows[i] = { text = m.text, mine = m.value, theirs = t and t.value, found = t ~= nil, score = score }
        sum += score * m.weight
        weight += m.weight
        met[i] = score > 0 and score >= Match.floor_of(m, keep or 0.9)
    end
    local extra = {}
    for _, t in ipairs(others) do
        if not taken[t.key] then extra[#extra + 1] = t.text end
    end
    local alike = weight > 0 and sum / weight or row.name == theirs.name and 1 or 0
    if (row.corrupted == true) ~= (theirs.corrupted == true) then alike *= 0.97 end
    return alike, rows, extra, met
end

local function least(m, keep)
    local v = math.abs(m.value)
    if m.exact then return v end
    if v % 1 ~= 0 then return math.floor(v * keep * 10) / 10 end
    if v <= 5 then return v end
    return v <= 12 and math.max(1, v - 1) or math.floor(v * keep)
end

function Match.floor_of(m, keep)
    if not m.value or m.value == 0 then return 1 end
    return least(m, keep) / math.abs(m.value) - 1e-6
end

local function category_of(row)
    local ok, filters = pcall(core.market.filters)
    if not ok or type(filters) ~= "table" then return nil end
    local want, word = CATEGORY[row.class], tostring(row.class_name or row.class):lower():gsub("staves$", "staff"):gsub("s$", "")
    for _, g in ipairs(filters.groups or {}) do
        for _, f in ipairs(g.filters or {}) do
            if f.id == "category" then
                local named = nil
                for _, o in ipairs(f.options or {}) do
                    if want and o.id == want then return o.id, g.id end
                    if o.id and tostring(o.text):lower():gsub("s$", "") == word then named = o.id end
                end
                return named, g.id
            end
        end
    end
    return nil
end


local function query_of(q, list, need, keep)
    local filters, stats = {}, 0
    for _, m in ipairs(list) do
        if m.filter then
            local group = m.group or "equipment_filters"
            q.filters[group] = q.filters[group] or { filters = {} }
            q.filters[group].filters[m.filter] = { min = least(m, keep) }
        else
            stats += 1
            for _, id in ipairs(m.ids) do
                local f = { id = id }
                if m.value and m.value ~= 0 then
                    local low = least(m, keep)
                    if m.value < 0 then f.max = -low else f.min = low end
                end
                filters[#filters + 1] = f
            end
        end
    end
    if stats > 0 then q.stats = { { type = "count", min = math.clamp(need - (#list - stats), 1, stats), filters = filters } } end
    return q
end

local function combos(list, drop)
    local out = {}
    local function go(from, left, picked, weight)
        if left == 0 then
            out[#out + 1] = { gone = table.clone(picked), weight = weight }
            return
        end
        for i = from, #list do
            picked[#picked + 1] = i
            go(i + 1, left - 1, picked, weight + list[i].weight)
            picked[#picked] = nil
        end
    end
    go(1, drop, {}, 0)
    table.sort(out, function(a, b) return a.weight < b.weight end)
    return out
end

function Match.quest(row)
    local list = Match.traits(row)
    local unique, rare, gem = row.rarity == "unique", row.rarity == "rare", tostring(row.class):find("Skill Gem", 1, true) ~= nil
    local able, secret = {}, false
    for i, m in ipairs(list) do
        m.index = i
        if m.line then m.ids = ids_of(m.line) end
        if m.secret then secret = true end
        if m.filter or #m.ids > 0 then able[#able + 1] = m end
    end
    local major = {}
    for _, m in ipairs(able) do
        if unique or not rare or m.weight >= MINOR then major[#major + 1] = m end
    end
    if #major == 0 then major = able end
    table.sort(major, function(a, b) return a.weight > b.weight end)
    while #major > SEARCH_MAX do table.remove(major) end
    local category, group = nil, nil
    if rare then category, group = category_of(row) end

    local Q = { row = row, secret = secret, gem = gem, list = list, major = major, level = secret and #major or 0, mode = "probe", keeps = unique and UNIQUE_KEEP or KEEP }
    local deepest = rare and math.min(LEVELS_MAX, #major - 1) or math.min(LEVELS_MAX, #major)

    local function fresh()
        local q = { status = "securable", sort = { key = "price", dir = "asc" }, filters = { trade_filters = { filters = { collapse = { option = "true" } } } } }
        local kind = {}
        if unique then
            q.term, q.type, kind.rarity = row.unique_name, row.name, { option = "unique" }
            q.filters.type_filters = { filters = kind }
        else
            if category then kind.category = { option = category } else q.type = row.name end
            if not gem then kind.rarity = { option = row.rarity == "normal" and "normal" or "nonunique" } end
            q.filters[group or "type_filters"] = { filters = kind }
        end
        return q
    end

    function Q.keep()
        return Q.keeps[math.min(Q.level, #Q.keeps)]
    end

    function Q.what()
        if Q.level == 0 then return "one just as good" end
        if Q.level >= #major then return unique and "every " .. row.unique_name or "the same base" end
        return Q.level == 1 and "one with a single mod missing" or "one with " .. Q.level .. " mods missing"
    end

    function Q.query()
        if Q.mode == "combo" then
            local gone, keep = Q.combos[Q.combo].gone, {}
            for i, m in ipairs(major) do
                if not table.find(gone, i) then keep[#keep + 1] = m end
            end
            return query_of(fresh(), keep, #keep, Q.keep())
        end
        if Q.level >= #major then return fresh() end
        if gem then return query_of(fresh(), { table.unpack(major, 1, #major - Q.level) }, 0, 1) end
        if Q.level >= 2 or Q.level == #major - 1 then
            local stats = {}
            for _, m in ipairs(major) do
                if not m.filter then stats[#stats + 1] = m end
            end
            if #stats > 0 then return query_of(fresh(), stats, math.max(1, math.min(#stats, #major - Q.level)), Q.keep()) end
        end
        return query_of(fresh(), major, #major - Q.level, Q.keep())
    end

    function Q.pages()
        return Q.mode == "combo" and 1 or secret and 6 or 3
    end

    function Q.answered(complete, hits)
        if Q.mode == "probe" then
            if hits > 0 and (complete or gem or Q.level == 0 or Q.level >= #major) then return "done" end
            if hits > 0 then
                Q.combos, Q.combo, Q.mode = combos(major, Q.level), 1, "combo"
                return
            end
        elseif Q.combo < math.min(COMBO_MAX, #Q.combos) then
            Q.combo += 1
            return
        else
            return "done"
        end
        if Q.level >= deepest then return "done" end
        Q.level += 1
    end

    function Q.jump(level)
        Q.level = math.clamp(level or 0, 0, #major)
    end

    return Q
end

function Match.verdict(quest, offers)
    local keep = quest.keep()
    local need = math.max(quest.level >= #quest.major and 0 or 1, #quest.major - quest.level)
    local able = {}
    for _, o in ipairs(offers) do
        o.has = 0
        for _, m in ipairs(quest.major) do
            local r = o.rows[m.index]
            if r.score > 0 and r.score >= Match.floor_of(m, keep) then o.has += 1 end
        end
        local same_roll = true
        for i, m in ipairs(quest.list) do
            if m.secret and o.rows[i].score < 1 then same_roll = false end
        end
        if quest.gem or o.has >= need and same_roll then able[#able + 1] = o end
    end
    if #able == 0 or #quest.major == 0 and quest.row.rarity == "rare" then return nil end
    local function covers(a, b)
        for _, m in ipairs(quest.major) do
            local low = Match.floor_of(m, keep)
            local x, y = a.rows[m.index].score, b.rows[m.index].score
            if y > 0 and y >= low and not (x > 0 and x >= low) then return false end
        end
        return true
    end
    local solid, thin = 0, {}
    for _, o in ipairs(able) do
        local prices = {}
        for _, other in ipairs(able) do
            if covers(other, o) then prices[#prices + 1] = other.chaos end
        end
        table.sort(prices)
        local middle = prices[(#prices + 1) // 2]
        while #prices > 2 and prices[1] < middle * 0.4 do table.remove(prices, 1) end
        if #prices >= 2 then solid = math.max(solid, prices[math.min(2, (#prices + 1) // 2)]) else thin[#thin + 1] = prices[1] end
    end
    table.sort(thin)
    local lone = thin[(#thin + 1) // 2]
    local chaos = solid > 0 and solid or lone
    return { chaos = chaos, count = #able, level = quest.secret and 0 or quest.level }
end

function Match.forget()
    stat_lists = {}
end

return Match
