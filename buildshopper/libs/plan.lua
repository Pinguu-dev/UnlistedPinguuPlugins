local Coins = require("coins")
local Match = require("match")
local Needs = require("needs")
local Picker = require("picker")
local Pob = require("pob")
local Shopper = require("shopper")

local NOTE_MS = 12000
local KEEP_LIKE, KEEP_CHEAP, KEEP_RES = 9, 8, 6
local UNIT_EX = 2
local KICK_S = 0.0025
local FIXES = { fix = 3, force = 5 }
local MIRROR = 60
local ROUNDS = { "fix", "force", "force" }
local CAN_FIX = { Ring = true, Amulet = true, Belt = true, ["Body Armour"] = true, Helmet = true, Gloves = true, Boots = true, Shield = true, TowerShield = true, CrestShield = true, Buckler = true, Focus = true }
local OWN_SOURCES = { "equipment", "flasks", "main" }

local Plan = { build = nil, slots = {}, chosen = {}, have = nil, aim = nil, total = 0, gems = {}, popped = {} }

local store, save = nil, nil
local dirty_own, dirty_pick = true, true
local solver, fix_round = nil, nil

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function rows_of(v)
    return type(v) == "table" and v or {}
end

local function sig_of(row)
    local parts = { row.id, row.rarity, tostring(row.unique_name) }
    for _, m in ipairs(rows_of(row.mods)) do parts[#parts + 1] = table.concat(rows_of(m.text), "/") end
    return "s" .. core.util.fnv1a(table.concat(parts, "|"))
end

function Plan.say(kind, text)
    Plan.note = { kind = kind, text = text, at = core.get_update_time() }
end

function Plan.current_note()
    local n = Plan.note
    return n and core.get_update_time() - n.at < NOTE_MS and n or nil
end

local function use(build)
    Plan.build, Plan.slots, Plan.chosen = build, build.slots, {}
    local mirror = false
    for _, s in ipairs(build.slots) do
        s.sig, s.name, s.base, s.rarity = sig_of(s.row), s.row.unique_name or s.row.name, s.row.name, s.row.rarity
        s.gain, s.need, s.times, s.cands, s.searched = Needs.gains(s.row), s.row.need, 1, {}, false
        if s.name == "Kalandra's Touch" then mirror = s.key end
    end
    for _, s in ipairs(build.slots) do
        if mirror and s.key ~= mirror and (s.key == "ring1" or s.key == "ring2") then s.times = 2 end
    end
    Plan.aim, Plan.have = Needs.goal(build), nil
    Plan.total, Plan.todo, Plan.missing, Plan.owned = 0, #build.slots, 0, 0
    solver = nil
    dirty_own, dirty_pick = true, true
end

function Plan.load(xml, code, set)
    local ok, build, why = pcall(Pob.read, xml, set)
    if not ok then
        core.log_error("Build Shopper: import failed: " .. tostring(build))
        build, why = nil, "This code could not be read."
    end
    if not build then return false, why end
    if code ~= store.code then store.found, store.pins = {}, {} end
    store.code, store.set = code, build.set
    use(build)
    save()
    return true
end

function Plan.import(text)
    local xml, code = Pob.xml(text)
    if not xml then return Plan.say("error", code) end
    local ok, why = Plan.load(xml, code)
    if not ok then return Plan.say("error", why) end
    local b = Plan.build
    Plan.say(#b.unknown > 0 and "warning" or "success", #b.unknown > 0 and "Loaded, but I do not know: " .. table.concat(b.unknown, ", ") or "Build loaded, " .. #b.slots .. " pieces.")
end

function Plan.setup(data, on_save)
    store, save = data, on_save
    if store.code then
        local xml = Pob.xml(store.code)
        if xml then Plan.load(xml, store.code, store.set) end
    end
end

function Plan.forget()
    Shopper.stop()
    store.code, store.set, store.found, store.pins = nil, nil, {}, {}
    Plan.build, Plan.slots, Plan.chosen, Plan.note = nil, {}, {}, nil
    save()
end

function Plan.choose_set(i)
    local xml = Pob.xml(store.code)
    if xml then Plan.load(xml, store.code, i) end
end

function Plan.mode()
    return store.mode or 2
end

function Plan.set_mode(i)
    store.mode, dirty_pick = i, true
    save()
end

function Plan.pinned(slot)
    return store.pins[slot.key]
end

function Plan.pin(slot, id)
    store.pins[slot.key], dirty_pick = id, true
    save()
end

function Plan.mark()
    dirty_own, dirty_pick = true, true
end

local function read_own()
    dirty_own = false
    local own = {}
    local function add(row, id)
        if type(row) == "table" and row.name then
            Shopper.readable(row)
            own[#own + 1] = { row = row, id = "own " .. id .. sig_of(row) }
        end
    end
    for _, inv in ipairs(OWN_SOURCES) do
        for i, row in ipairs(rows_of(call(core.inventory.get_items, inv, { details = true }))) do add(row, inv .. tostring(row.slot_name or row.x and row.x .. "," .. tostring(row.y) or i)) end
    end
    for i, j in ipairs(rows_of(call(core.passives.get_jewels))) do add(j.item, "jewel" .. i) end
    Plan.own = own
    local gems = {}
    for _, g in ipairs(rows_of(call(core.gems.get_skills))) do
        if g.name then gems[g.name] = true end
        for _, support in ipairs(rows_of(g.supports)) do gems[tostring(support.name or support.gem_name)] = true end
    end
    Plan.own_gems = gems
end

local function gems_priced()
    local total = 0
    for _, g in ipairs(Plan.build.gems) do
        g.owned = g.kind ~= "rune" and Plan.own_gems[g.name] == true
        local p = g.kind ~= "skill" and call(core.economy.get_price, g.name)
        g.chaos = type(p) == "table" and p.chaos and p.chaos > 0 and p.chaos or nil
        if g.chaos and not g.owned then total += g.chaos * (g.kind == "rune" and g.count or 1) end
    end
    table.sort(Plan.build.gems, function(a, b)
        local x, y = a.chaos or 0, b.chaos or 0
        if x ~= y then return x > y end
        return a.kind .. a.name < b.kind .. b.name
    end)
    Plan.gem_total = total
end

local function apply()
    local worth = solver.worth
    local chosen, have = solver.result()
    Plan.chosen, Plan.have = chosen, have
    local total, sum, n, missing, todo, owned = 0, 0, 0, 0, 0, 0
    for _, s in ipairs(Plan.slots) do
        local c = chosen[s.key]
        if c then
            total += c.chaos
            sum += c.alike
            n += 1
            if c.owned then owned += 1 end
        elseif s.searched then
            missing += 1
        else
            todo += 1
        end
        local show = table.clone(s.cands)
        table.sort(show, function(a, b) return worth(a) < worth(b) end)
        if c then
            local at = table.find(show, c)
            table.remove(show, at)
            table.insert(show, 1, c)
        end
        s.best = show
    end
    Plan.total, Plan.alike, Plan.missing, Plan.todo, Plan.owned = total, n > 0 and sum / n or 0, missing, todo, owned
end

local function solve()
    dirty_pick = false
    for _, s in ipairs(Plan.slots) do
        local found = store.found[s.sig]
        s.cands, s.searched = {}, found ~= nil
        s.at = found and found.at
        local wish = { row = s.row, list = Match.listed(s.row) }
        for _, o in ipairs(Plan.own) do
            local fits = o.row.class == s.row.class and (s.row.rarity == "unique" and o.row.unique_name == s.row.unique_name or s.row.rarity ~= "unique" and o.row.rarity ~= "unique")
            local c = fits and Shopper.candidate(wish, o.row, "own") or nil
            if c then
                c.id, c.chaos, c.owned = o.id, 0, true
                s.cands[#s.cands + 1] = c
            end
        end
        for _, c in ipairs(found and found.cands or {}) do s.cands[#s.cands + 1] = c end
        local real = false
        for _, c in ipairs(s.cands) do real = real or c.step ~= "swap" end
        for _, c in ipairs(s.cands) do c.spare = c.step == "swap" and real and Plan.mode() > 1 or nil end
        if found then table.sort(s.cands, function(a, b) return a.chaos < b.chaos end) end
    end
    local unit = (Coins.value("exalted") or 1) * UNIT_EX
    solver = Picker.solve(Plan.slots, Plan.aim, Picker.MODES[Plan.mode()].pay, store.pins, unit)
    apply()
end

local repair_now = nil

function Plan.refresh()
    if not Plan.build or not Coins.ready() then return end
    if not dirty_own and not dirty_pick then
        local started, better, rested = os.clock(), false, false
        while solver and os.clock() - started < KICK_S do
            local more, won = solver.kick()
            better = better or won
            if not more then
                rested = true
                break
            end
        end
        if better then apply() end
        if rested and fix_round then repair_now() end
        return
    end
    if dirty_own then
        read_own()
        gems_priced()
    end
    solve()
end

local function trimmed(cands)
    if #cands <= KEEP_LIKE + KEEP_CHEAP + KEEP_RES then return cands end
    local keep, out = {}, {}
    local function take(n, better)
        table.sort(cands, better)
        for i = 1, #cands do
            local c = cands[i]
            if n == 0 then break end
            if not keep[c] then
                keep[c], n = true, n - 1
                out[#out + 1] = c
            end
        end
    end
    local function res(c) return c.gain.fire + c.gain.cold + c.gain.lightning + c.gain.chaos * 0.4 + c.alike * 40 end
    take(KEEP_LIKE, function(a, b)
        if a.alike ~= b.alike then return a.alike > b.alike end
        return a.chaos < b.chaos
    end)
    take(KEEP_CHEAP, function(a, b)
        local x, y = a.alike >= 0.6, b.alike >= 0.6
        if x ~= y then return x end
        return a.chaos < b.chaos
    end)
    take(KEEP_RES, function(a, b) return res(a) > res(b) end)
    return out
end

local function on_found(entry)
    local old = entry.steps and store.found[entry.sig]
    if old then
        local known = {}
        for _, c in ipairs(entry.cands) do known[c.id] = true end
        for _, c in ipairs(old.cands) do
            if not known[c.id] then entry.cands[#entry.cands + 1] = c end
        end
    end
    store.found[entry.sig] = { at = os.time(), cands = trimmed(entry.cands) }
    local now = core.get_update_time()
    for _, s in ipairs(Plan.slots) do
        if s.sig == entry.sig then
            Plan.popped[s.key] = now
            if not old then store.pins[s.key] = nil end
        end
    end
    dirty_pick = true
    save()
end

local function repairs(way)
    local out, busy = {}, {}
    for _, e in ipairs(Needs.RES) do
        if Plan.have[e] < Plan.aim.goal[e] then
            local able = {}
            for _, s in ipairs(Plan.slots) do
                local c = Plan.chosen[s.key]
                if CAN_FIX[s.row.class] and s.rarity == "rare" and not store.pins[s.key] and not (c and c.owned) then
                    able[#able + 1] = { slot = s, now = (c and c.gain[e] or -100) - (s.times - 1) * MIRROR }
                end
            end
            table.sort(able, function(a, b) return a.now < b.now end)
            local n = 0
            for _, a in ipairs(able) do
                local s = a.slot
                if n == FIXES[way] then break end
                local entry = busy[s.sig]
                if not entry then
                    entry = { sig = s.sig, name = s.name, row = s.row, steps = {} }
                    busy[s.sig] = entry
                    out[#out + 1] = entry
                end
                entry.steps[#entry.steps + 1] = way .. " " .. e
                n += 1
            end
        end
    end
    return out
end

local function done(kind, text)
    Plan.say(kind, text)
    save()
    core.log("Build Shopper: " .. text)
end

local function repair()
    local round = fix_round
    fix_round = nil
    if Shopper.job then return end
    local more = repairs(ROUNDS[round])
    if #more == 0 then return end
    Shopper.start(more, on_found, function(kind, text)
        done(kind, kind == "success" and "Done, and looked for better resistances." or text)
        if kind == "success" and ROUNDS[round + 1] then fix_round = round + 1 end
    end, "Fixing resistances: ")
end

function Plan.search(only)
    if not Plan.build then return end
    local open = {}
    for _, s in ipairs(Plan.slots) do
        if not store.found[s.sig] then open[#open + 1] = s end
    end
    local list = only and { only } or #open > 0 and open or Plan.slots
    local entries, seen = {}, {}
    for _, s in ipairs(list) do
        if not seen[s.sig] then
            seen[s.sig] = true
            entries[#entries + 1] = { sig = s.sig, name = s.name, row = s.row }
        end
    end
    Plan.note, fix_round = nil, nil
    Shopper.start(entries, on_found, function(kind, text)
        done(kind, text)
        if not only and kind == "success" then fix_round = 1 end
    end)
end

repair_now = repair

function Plan.visit(slot, offer, travel)
    Plan.note = nil
    Shopper.visit({ sig = slot.sig, name = slot.name, row = slot.row }, offer, travel, function(kind, text, extra)
        Plan.say(kind, text)
        local found = store.found[slot.sig]
        if extra and extra.gone and found then
            for i, c in ipairs(found.cands) do
                if c.id == extra.gone then
                    table.remove(found.cands, i)
                    break
                end
            end
            store.pins[slot.key], dirty_pick = nil, true
            save()
        end
    end)
end

return Plan
