local M = require("model")

local E = { worn = {}, wishes = {}, tree = {}, owned = {}, market = {}, rev = 0, hash = {} }

local LIVE_MAX = 8
local SLICE_MS = 2.5
local TREE_DEPTH = 6
local PATHS_PER_CALL = 20
local LOAD_RETRY_MS = 1500
local LOAD_TRIES = 4

local CLASS_TAGS = {
    Helmet = { "helmet", "armour" }, ["Body Armour"] = { "body_armour", "armour" }, Gloves = { "gloves", "armour" },
    Boots = { "boots", "armour" }, Shield = { "shield", "armour" }, Buckler = { "shield", "buckler", "armour" },
    Focus = { "focus", "armour" }, Quiver = { "quiver" }, Ring = { "ring" }, Amulet = { "amulet" }, Belt = { "belt" },
    Wand = { "wand", "weapon", "one_hand_weapon", "onehand" }, Sceptre = { "sceptre", "weapon", "one_hand_weapon", "onehand" },
    Staff = { "staff", "weapon", "two_hand_weapon", "twohand" }, Warstaff = { "warstaff", "weapon", "two_hand_weapon", "twohand" },
    Bow = { "bow", "weapon", "ranged", "two_hand_weapon", "twohand" }, Crossbow = { "crossbow", "weapon", "ranged", "two_hand_weapon", "twohand" },
    Spear = { "spear", "weapon", "one_hand_weapon", "onehand" }, Dagger = { "dagger", "weapon", "one_hand_weapon", "onehand" },
    Claw = { "claw", "weapon", "one_hand_weapon", "onehand" }, Flail = { "flail", "weapon", "one_hand_weapon", "onehand" },
    ["One Hand Sword"] = { "sword", "weapon", "one_hand_weapon", "onehand" }, ["Two Hand Sword"] = { "sword", "weapon", "two_hand_weapon", "twohand" },
    ["One Hand Axe"] = { "axe", "weapon", "one_hand_weapon", "onehand" }, ["Two Hand Axe"] = { "axe", "weapon", "two_hand_weapon", "twohand" },
    ["One Hand Mace"] = { "mace", "weapon", "one_hand_weapon", "onehand" }, ["Two Hand Mace"] = { "mace", "weapon", "two_hand_weapon", "twohand" },
    Jewel = { "jewel" },
}
local CASTER = { Wand = true, Sceptre = true, Staff = true }
local GEAR_LAYOUT = { grid = true, normal = true, premium = true, quad = true }

local job = nil
local waiting = {}
local loader = nil

local function opts(slots)
    return { main_skill = M.skill(), slots = slots }
end

local function gains(r)
    local res = r.res_delta or {}
    return {
        dps = r.dps_pct or 0, ehp = r.ehp_pct or 0, life = r.life_delta or 0, es = r.es_delta or 0,
        fire = res.fire or 0, cold = res.cold or 0, lightning = res.lightning or 0, chaos = res.chaos or 0,
        ok = r.requirements_ok, slot = r.slot, unparsed = r.unparsed, notes = r.notes,
    }
end

E.gains = gains

function E.score(g, focus)
    if focus == 2 then return g.dps + 0.15 * g.ehp end
    if focus == 3 then return g.ehp + 0.15 * g.dps end
    return g.dps + 0.7 * g.ehp
end

function E.copy_item(row, mods)
    local c = table.clone(row)
    c.mods = mods or table.clone(row.mods or {})
    return c
end

function E.mod_values(id, count, roll)
    local m = M.call(core.data.get, "Mods:" .. id)
    if not m then return nil end
    local values = {}
    for i = 1, count do
        local lo, hi = m["Stat" .. i .. "Value_min"] or 0, m["Stat" .. i .. "Value_max"] or 0
        values[i] = roll == "max" and hi or roll == "min" and lo or math.floor((lo + hi) / 2 + 0.5)
    end
    return values
end

function E.slot_mods(row, ilvl)
    local tags = table.clone(CLASS_TAGS[tostring(row.class)] or {})
    for _, t in ipairs(M.list(M.call(core.data.get_base_tags, row))) do tags[#tags + 1] = t end
    local best, order = {}, {}
    for _, q in ipairs(M.list(M.call(core.data.get_spawnable_mods, tags, { ilvl = ilvl or 82, domain = "item" }))) do
        if q.generation == "prefix" or q.generation == "suffix" then
            local key = q.generation .. q.mod_type
            if not best[key] then
                best[key] = q
                order[#order + 1] = key
            elseif q.tier < best[key].tier then
                best[key] = q
            end
        end
    end
    local out = {}
    for _, key in ipairs(order) do out[#out + 1] = best[key] end
    return out
end

local function add(j, run, apply)
    j.tasks[#j.tasks + 1] = { run = run, apply = apply }
end

local function expand(j, fn)
    j.tasks[#j.tasks + 1] = { expand = fn }
end

local builders = {}

local NUMBERS = { "dps", "ehp", "life", "es", "fire", "cold", "lightning", "chaos" }

local function minus(a, b)
    local out = table.clone(a)
    for _, k in ipairs(NUMBERS) do out[k] = a[k] - b[k] end
    return out
end

local function with_base(j, row, slot, fn)
    add(j, function() return M.call(core.build.evaluate, row, opts({ slot.pob })) end, function(r) fn(gains(r)) end)
end

function builders.worn(j)
    E.worn = {}
    for _, s in ipairs(M.SLOTS) do
        local row = not s.swap and M.worn(s.key)
        if row then
            with_base(j, row, s, function(base)
                local list = {}
                E.worn[s.key] = list
                for i in ipairs(row.mods or {}) do
                    local c = E.copy_item(row)
                    table.remove(c.mods, i)
                    add(j, function() return M.call(core.build.evaluate, c, opts({ s.pob })) end, function(r)
                        list[i] = minus(base, gains(r))
                    end)
                end
            end)
        end
    end
end

local function wish(j, s, row, base, q)
    local values = E.mod_values(q.id, #q.stats)
    if not values then return end
    local m = { id = q.id, values = values, kind = q.generation, implicit = false, enchant = false }
    local families = M.state.families[s.key] or {}
    local mods, old = {}, nil
    for i, w in ipairs(row.mods or {}) do
        if w.kind == q.generation and families[i] == q.family then old = w else mods[#mods + 1] = w end
    end
    mods[#mods + 1] = m
    local c = E.copy_item(row, mods)
    add(j, function() return M.call(core.build.evaluate, c, opts({ s.pob })) end, function(r)
        local g = minus(gains(r), base)
        if math.abs(g.dps) > 0.05 or math.abs(g.ehp) > 0.05 then
            g.slot, g.id, g.kind, g.text = s.label, q.id, q.generation, M.mod_text(m)
            g.replaces = old and M.mod_text(old) or nil
            E.wishes[#E.wishes + 1] = g
        end
    end)
end

function builders.wishes(j)
    E.wishes = {}
    for _, s in ipairs(M.SLOTS) do
        local row = not s.swap and M.worn(s.key)
        if row and row.rarity ~= "unique" then
            with_base(j, row, s, function(base)
                expand(j, function()
                    for _, q in ipairs(E.slot_mods(row)) do
                        if not (CASTER[tostring(row.class)] and q.id:sub(1, 5) == "Local") then wish(j, s, row, base, q) end
                    end
                end)
            end)
        end
    end
end

local tree_cache = nil

local function find_paths(tree)
    local have = M.state.allocated or {}
    local parent, depth, queue = {}, {}, {}
    for id in pairs(have) do
        local n = tree.nodes[id]
        if n and n.kind ~= "ascendancy" then
            depth[id] = 0
            queue[#queue + 1] = id
        end
    end
    local out, at = {}, 1
    while queue[at] do
        local id = queue[at]
        at = at + 1
        if depth[id] < TREE_DEPTH then
            for _, to in ipairs(M.list(tree.nodes[id].out)) do
                local n = tree.nodes[to]
                if n and not depth[to] and not have[to] and n.kind ~= "ascendancy" and n.kind ~= "class_start" then
                    depth[to] = depth[id] + 1
                    parent[to] = id
                    queue[#queue + 1] = to
                    if n.kind == "notable" or n.kind == "keystone" then
                        local path, p = {}, to
                        while p and not have[p] do
                            table.insert(path, 1, p)
                            p = parent[p]
                        end
                        out[#out + 1] = { id = to, name = n.name, kind = n.kind, path = path }
                    end
                end
            end
        end
    end
    return out
end

function builders.tree(j)
    E.tree = {}
    add(j, function()
        if tree_cache then return tree_cache end
        return M.call(core.build.get_tree)
    end, function(tree)
        tree_cache = tree
        local found = find_paths(tree)
        for first = 1, #found, PATHS_PER_CALL do
            local paths, part = {}, {}
            for i = first, math.min(#found, first + PATHS_PER_CALL - 1) do
                part[#part + 1] = found[i]
                paths[#paths + 1] = found[i].path
            end
            add(j, function() return M.call(core.build.node_power, { paths = paths }) end, function(rows)
                for i, r in ipairs(rows) do
                    if not r.error then
                        local g = gains(r)
                        local f = part[i]
                        g.slot, g.id, g.name, g.kind, g.cost, g.path = nil, f.id, f.name, f.kind, #f.path, f.path
                        E.tree[#E.tree + 1] = g
                    end
                end
            end)
        end
    end)
end

local function candidate(j, list, row, where, extra)
    if row.identified == false or not CLASS_TAGS[tostring(row.class)] then return end
    add(j, function() return M.call(core.build.evaluate, row, opts()) end, function(r)
        local g = gains(r)
        g.row, g.where, g.slots = row, where, r.slots
        for k, v in pairs(extra or {}) do g[k] = v end
        list[#list + 1] = g
    end)
end

function builders.owned(j)
    E.owned = {}
    local list = E.owned
    expand(j, function()
        for _, row in ipairs(M.list(M.call(core.inventory.get_items, "main"))) do candidate(j, list, row, "Inventory") end
    end)
    local tabs = M.list(M.call(core.stash.get_tab_state))
    local names = {}
    E.tabs_open, E.tabs_total = 0, 0
    for _, t in ipairs(tabs) do names[t.record] = t.name end
    for _, t in ipairs(tabs) do
        if GEAR_LAYOUT[t.layout] and not t.parent then
            E.tabs_total = E.tabs_total + 1
            if t.loaded then E.tabs_open = E.tabs_open + 1 end
        end
        if t.loaded then
            expand(j, function()
                local where = "Stash: " .. tostring(names[t.parent or t.record] or t.name or t.record)
                for _, row in ipairs(M.list(M.call(core.stash.get_items, { record = t.record }))) do candidate(j, list, row, where) end
            end)
        end
    end
end

function builders.market(j)
    E.market = {}
    local list = E.market
    local rows, why = M.call(core.market.results, 100)
    E.market_note = not rows and tostring(why) or nil
    for _, r in ipairs(M.list(rows)) do
        if r.item and not r.gone then
            local price = r.price and r.price.amount and (tostring(r.price.amount) .. " " .. tostring(r.price.currency)) or "no price"
            candidate(j, list, r.item, "Trade", { price = price, listing = r.index })
        end
    end
end

E.TITLES = { worn = "Rating your worn mods", wishes = "Testing new mods", tree = "Testing passives", owned = "Testing your items", market = "Testing trade results" }

function E.start(kinds)
    for _, kind in ipairs(kinds) do
        local known = job and job.kind == kind
        for _, k in ipairs(waiting) do known = known or k == kind end
        if not known then waiting[#waiting + 1] = kind end
    end
end

function E.stop()
    job, waiting, loader = nil, {}, nil
    E.rev = E.rev + 1
end

function E.busy()
    return job ~= nil or #waiting > 0 or loader ~= nil
end

function E.progress()
    if loader then return "Loading stash tabs", loader.done or 0, loader.total or 0 end
    if job then return E.TITLES[job.kind], job.done, #job.tasks end
    if waiting[1] then return "Waiting for Path of Building", 0, 0 end
end

function E.stale(kind)
    return E.hash[kind] ~= nil and E.hash[kind] ~= M.hash()
end

function E.load_stash()
    loader = { asked = {}, tries = {} }
end

local function step_loader(now)
    local open = M.call(core.game_ui.is_open, "stash")
    if not open then
        loader = nil
        E.note = "Open your stash first. Loaded tabs are tested without it."
        E.start({ "owned" })
        return
    end
    local done, total, sent, left = 0, 0, false, false
    for _, t in ipairs(M.list(M.call(core.stash.get_tab_state))) do
        if GEAR_LAYOUT[t.layout] and not t.parent then
            total = total + 1
            local tries = loader.tries[t.record] or 0
            if t.loaded then
                done = done + 1
            elseif tries < LOAD_TRIES then
                left = true
                if not sent and now - (loader.asked[t.record] or -math.huge) > LOAD_RETRY_MS then
                    loader.asked[t.record], loader.tries[t.record] = now, tries + 1
                    M.call(core.stash.load_tab, { record = t.record })
                    sent = true
                end
            end
        end
    end
    loader.done, loader.total = done, total
    if not left then
        loader = nil
        E.note = done < total and ((total - done) .. " stash tabs did not load.") or nil
        E.start({ "owned" })
    end
end

local function finish(task, r, why)
    job.done = job.done + 1
    if r then
        task.apply(r)
    else
        job.failed = job.failed + 1
        E.last_error = tostring(why)
    end
end

function E.step(now)
    if loader then
        step_loader(now)
        return
    end
    if not job then
        if not waiting[1] or not M.ready() then return end
        job = { kind = table.remove(waiting, 1), tasks = {}, live = {}, next = 1, done = 0, failed = 0 }
        E.hash[job.kind] = M.hash()
        builders[job.kind](job)
        E.rev = E.rev + 1
        return
    end
    local t0 = core.get_update_time()
    local keep = {}
    for _, task in ipairs(job.live) do
        local r, why = task.run()
        if not r and why == "pending" then keep[#keep + 1] = task else finish(task, r, why) end
    end
    job.live = keep
    while #job.live < LIVE_MAX and job.tasks[job.next] and core.get_update_time() - t0 < SLICE_MS do
        local task = job.tasks[job.next]
        job.next = job.next + 1
        if task.expand then
            job.done = job.done + 1
            task.expand()
            break
        end
        local r, why = task.run()
        if not r and why == "pending" then job.live[#job.live + 1] = task else finish(task, r, why) end
    end
    if not job.tasks[job.next] and #job.live == 0 then
        E.failed = job.failed
        E.done_kind = job.kind
        job = nil
        E.rev = E.rev + 1
    end
end

local sorted = {}

function E.sorted(kind, focus)
    local key = kind .. focus
    local hit = sorted[key]
    if hit and hit.rev == E.rev and hit.count == #E[kind] then return hit.rows end
    local rows = table.clone(E[kind])
    local function rate(g)
        local v = E.score(g, focus)
        return g.cost and v / g.cost or v
    end
    table.sort(rows, function(a, b)
        local ra, rb = rate(a), rate(b)
        if ra ~= rb then return ra > rb end
        return tostring(a.id or a.where) < tostring(b.id or b.where)
    end)
    sorted[key] = { rev = E.rev, count = #E[kind], rows = rows }
    return rows
end

function E.what_if(slot_name, change)
    local s = M.slot(slot_name)
    if not s then return nil, "unknown slot: use one of Weapon 1, Weapon 2, Helmet, Body Armour, Gloves, Boots, Amulet, Ring 1, Ring 2, Belt" end
    local row = M.worn(s.key)
    if not row then return nil, "nothing is worn in " .. s.pob end
    local drop = {}
    for _, i in ipairs(M.list(change.remove)) do drop[tonumber(i) or 0] = true end
    local mods = {}
    if not change.empty then
        for i, m in ipairs(row.mods or {}) do
            if not drop[i] then mods[#mods + 1] = m end
        end
    end
    local unknown = {}
    for _, a in ipairs(M.list(change.add)) do
        local id = type(a) == "table" and a.id or a
        local def = M.call(core.data.get, "Mods:" .. tostring(id))
        if def then
            local count = 0
            for i = 1, 6 do
                if (def["Stat" .. i .. "Value_max"] or 0) ~= 0 or (def["Stat" .. i .. "Value_min"] or 0) ~= 0 then count = i end
            end
            local values = type(a) == "table" and type(a.values) == "table" and a.values or E.mod_values(id, count)
            mods[#mods + 1] = { id = id, values = values, kind = def.GenerationType == 1 and "prefix" or "suffix", implicit = false, enchant = false }
        else
            unknown[#unknown + 1] = tostring(id)
        end
    end
    if #unknown > 0 then return nil, "unknown mod ids: " .. table.concat(unknown, ", ") .. " (find ids with build_find_mods)" end
    local c = E.copy_item(row, mods)
    if change.base then
        local b = M.call(core.data.get, "BaseItemTypes:" .. tostring(change.base))
        if not b then return nil, "unknown base id" end
        c.id, c.name, c.rarity, c.unique_name = change.base, b.Name, "rare", "What If"
    end
    if tonumber(change.quality) then c.quality = tonumber(change.quality) end
    local o = opts({ s.pob })
    o.timeout_ms = 200
    local r, why = M.call(core.build.evaluate, c, o)
    local b
    if r then b, why = M.call(core.build.evaluate, row, o) end
    if not b then
        if why == "pending" then return { status = "pending", hint = "Call the tool again with the same arguments." } end
        return nil, tostring(why)
    end
    local lines = {}
    for _, m in ipairs(mods) do lines[#lines + 1] = M.mod_text(m) end
    local g = minus(gains(r), gains(b))
    return {
        slot = r.slot, item = M.title(c), mods = lines, dps_pct = g.dps, ehp_pct = g.ehp, life = g.life, energy_shield = g.es,
        resistances = { fire = g.fire, cold = g.cold, lightning = g.lightning, chaos = g.chaos }, resistance_over_cap_after = r.res_over_after, requirements_ok = r.requirements_ok, missing = r.missing,
        not_understood_by_pob = r.unparsed, notes = r.notes,
    }
end

return E
