local M = {}

M.SLOTS = {
    { key = "weapon1", pob = "Weapon 1", label = "Weapon" },
    { key = "offhand1", pob = "Weapon 2", label = "Off hand" },
    { key = "helm", pob = "Helmet", label = "Helmet" },
    { key = "body", pob = "Body Armour", label = "Body armour" },
    { key = "gloves", pob = "Gloves", label = "Gloves" },
    { key = "boots", pob = "Boots", label = "Boots" },
    { key = "amulet", pob = "Amulet", label = "Amulet" },
    { key = "ring1", pob = "Ring 1", label = "Ring 1" },
    { key = "ring2", pob = "Ring 2", label = "Ring 2" },
    { key = "belt", pob = "Belt", label = "Belt" },
    { key = "weapon2", pob = "Weapon 1 Swap", label = "Weapon (set 2)", swap = true },
    { key = "offhand2", pob = "Weapon 2 Swap", label = "Off hand (set 2)", swap = true },
}

M.state = { rev = 0, items = {}, extra = {}, jewels = {}, nodes = {}, small = {}, groups = {}, warnings = {}, runes = {}, tiers = {}, families = {} }

local dirty = true
local hash = nil
local checked_at = -math.huge
local wanted_skill = nil
local node_cache = {}
local text_cache = {}
local text_count = 0

function M.call(fn, ...)
    if type(fn) ~= "function" then return nil, "unavailable" end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil, tostring(a) end
    return a, b
end

local call = M.call

function M.list(v)
    return type(v) == "table" and v or {}
end

function M.mark()
    dirty = true
end

function M.set_skill(name)
    if wanted_skill ~= name then
        wanted_skill = name
        M.state.pending = true
        M.state.sum_error = nil
        M.state.rev = M.state.rev + 1
    end
end

function M.skill()
    return wanted_skill
end

function M.slot(name)
    local want = tostring(name or ""):lower()
    for _, s in ipairs(M.SLOTS) do
        if s.key == want or s.pob:lower() == want or s.label:lower() == want then return s end
    end
end

function M.worn(key)
    for _, row in ipairs(M.state.items) do
        if row.slot_name == key then return row end
    end
end

function M.mod_text(m)
    local key = tostring(m.id) .. ":" .. table.concat(m.values or {}, ",")
    local hit = text_cache[key]
    if hit == nil then
        if text_count > 4000 then text_cache, text_count = {}, 0 end
        hit = table.concat(M.list(call(core.data.mod_text, m.id, m.values)), " / ")
        text_cache[key] = hit
        text_count = text_count + 1
    end
    return hit
end

function M.node(id)
    if node_cache[id] == nil then node_cache[id] = call(core.passives.get_node, id) or false end
    return node_cache[id] or nil
end

function M.title(row)
    local unique = row.unique_name
    if unique and unique ~= "" then return unique .. " (" .. tostring(row.name) .. ")" end
    return tostring(row.name)
end

local function read_passives(s)
    s.nodes, s.small = {}, {}
    local lines, order = {}, {}
    s.small_count = 0
    s.allocated = {}
    for _, a in ipairs(M.list(call(core.passives.get_allocated))) do
        s.allocated[a.graph_id] = true
        local info = M.node(a.graph_id)
        local stats = info and M.list(info.stats) or {}
        if a.kind == "normal" then
            s.small_count = s.small_count + 1
            for _, l in ipairs(stats) do
                if not lines[l] then
                    lines[l] = 0
                    order[#order + 1] = l
                end
                lines[l] = lines[l] + 1
            end
        elseif a.kind ~= "jewel_socket" then
            s.nodes[#s.nodes + 1] = { id = a.graph_id, name = tostring(a.name or a.graph_id), kind = a.kind, stats = stats }
        end
    end
    table.sort(order, function(a, b)
        if lines[a] ~= lines[b] then return lines[a] > lines[b] end
        return a < b
    end)
    for _, l in ipairs(order) do s.small[#s.small + 1] = { text = l, count = lines[l] } end
    local rank = { ascendancy = 1, keystone = 2, notable = 3 }
    table.sort(s.nodes, function(a, b)
        local ra, rb = rank[a.kind] or 9, rank[b.kind] or 9
        if ra ~= rb then return ra < rb end
        return a.name < b.name
    end)
end

local function read_groups(s, snap)
    s.groups = {}
    local seen = {}
    for _, g in ipairs(M.list(snap.groups)) do
        local names, levels = {}, {}
        for _, gem in ipairs(M.list(g.gems)) do
            names[#names + 1] = gem.name or tostring(gem.skill_id):gsub("^Support", ""):gsub("Player%a*$", ""):gsub("(%l)(%u)", "%1 %2")
            levels[#levels + 1] = gem.level or 0
        end
        local key = table.concat(names, "|")
        if names[1] and not names[1]:find("DNT", 1, true) then
            local old = seen[key]
            if old then
                old.level = math.max(old.level, levels[1])
            else
                local supports = {}
                for i = 2, #names do supports[#supports + 1] = names[i] end
                old = { name = names[1], level = levels[1], supports = supports }
                seen[key] = old
                s.groups[#s.groups + 1] = old
            end
        end
    end
end

local function read_all()
    local s = M.state
    local snap, why = call(core.build.snapshot)
    if type(snap) ~= "table" then
        s.error = tostring(why)
        return false
    end
    s.error = nil
    s.snap = snap
    s.items = M.list(call(core.inventory.get_items, "equipment"))
    s.extra = {}
    for _, inv in ipairs({ "flasks", "charms" }) do
        for _, row in ipairs(M.list(call(core.inventory.get_items, inv))) do s.extra[#s.extra + 1] = row end
    end
    s.jewels = M.list(call(core.passives.get_jewels))
    s.points = call(core.passives.get_points)
    s.class = call(core.passives.get_class)
    s.runes = {}
    for _, it in ipairs(M.list(snap.items)) do
        local r = {}
        for line in tostring(it.text):gmatch("[^\n]+") do
            local rune = line:match("^Rune: (.+)")
            if rune and rune ~= "None" then r[#r + 1] = rune end
        end
        s.runes[it.slot] = r
    end
    s.tiers, s.families = {}, {}
    for _, row in ipairs(s.items) do
        local t, families = {}, {}
        for _, d in ipairs(M.list(call(core.inventory.get_mod_details, row, { inventory = "equipment" }))) do
            if d.tier and d.tier > 0 then t[d.index] = { d.tier, d.tier_count } end
            families[d.index] = d.group
        end
        s.tiers[row.slot_name] = t
        s.families[row.slot_name] = families
    end
    read_groups(s, snap)
    read_passives(s)
    return true
end

local RESISTANCES = { fire = "Fire", cold = "Cold", lightning = "Lightning", chaos = "Chaos" }
local offsets = { fire = 0, cold = 0, lightning = 0, chaos = 0 }
local sync_tries = 0
local sync_from, sync_at = nil, 0

local function sync_resistances(sum, now)
    local s = M.state
    local me = call(core.object_manager.get_local_player)
    if not me then return true end
    local config = table.clone(M.list(call(core.build.get_config)))
    local changed = config.resistancePenalty ~= -60
    s.res_off = nil
    if not changed then
        for key in pairs(RESISTANCES) do
            local real = call(me.get_stat, me, "uncapped_" .. key .. "_damage_resistance_%")
            local calculated = sum.stats[key .. "_res_total"]
            if real and calculated and math.abs(real - calculated) >= 1 then
                offsets[key] = offsets[key] + math.floor(real - calculated + 0.5)
                changed = true
            end
        end
    end
    if not changed then
        sync_tries = 0
        return true
    end
    if sync_tries >= 4 then
        s.res_off = true
        return true
    end
    sync_tries = sync_tries + 1
    config.resistancePenalty = -60
    local lines = {}
    for key, label in pairs(RESISTANCES) do
        if offsets[key] ~= 0 then lines[#lines + 1] = string.format("%+d%% to %s Resistance", offsets[key], label) end
    end
    table.sort(lines)
    config.customMods = table.concat(lines, "\n")
    if not call(core.build.set_config, config) then
        s.res_off = true
        return true
    end
    sync_from, sync_at = hash, now
    return false
end

function M.step(now)
    local s = M.state
    if dirty or now - checked_at > 2000 then
        checked_at = now
        local st, why = call(core.build.status)
        s.status = st
        s.status_error = not st and tostring(why) or nil
        local me = call(core.object_manager.get_local_player)
        s.vitals = me and call(me.get_vitals, me) or s.vitals
        local h = st and st.build_hash
        if dirty or h ~= hash or not s.snap then
            if read_all() then
                dirty = false
                hash = s.snap.build_hash
                s.pending = true
                s.sum_error = nil
                s.rev = s.rev + 1
            end
            return
        end
    end
    if sync_from then
        if sync_from == hash and now - sync_at < 10000 then return end
        sync_from = nil
    end
    if s.snap and s.pending then
        local sum, why = call(core.build.summary, wanted_skill and { main_skill = wanted_skill } or nil)
        if sum and not sync_resistances(sum, now) then return end
        if sum then
            s.sum = sum
            s.pending = false
            s.sum_error = nil
            s.warnings = M.list(sum.warnings)
            s.rev = s.rev + 1
        elseif why ~= "pending" then
            s.sum_error = tostring(why)
        end
    end
end

function M.ready()
    return M.state.sum ~= nil and not M.state.pending
end

function M.hash()
    return tostring(hash) .. "/" .. tostring(wanted_skill)
end

function M.value(label)
    local sum = M.state.sum
    if not sum then return nil end
    local c = sum.calibration and sum.calibration[label]
    return c and c.client or sum.stats[label]
end

return M
