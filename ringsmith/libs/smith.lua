local Recipe = require("recipe")
local Market = require("market")
local Walk = require("walk")

local Smith = { rings = {}, ring = nil, at = nil, place = nil, flags = {}, run = nil, note = nil, log = {}, spent = 0, vials = 0, winds = 0, active = {}, seen = {}, pending = false }

local BENCH = "ConquerorsBench"
local BENCH_PATH = "CraftingBenchConquerors"
local READ_MS, IDLE_MS = 250, 1500
local OPEN_MS, OPEN_RETRY_MS, MOVE_MS = 25000, 2500, 4000
local OMEN_MS, ACCEPT_MS, GAP_MS = 2500, 6000, 250
local WALK_MS = 40000
local TAB_MS, SETTLE_MS, FULL_MS = 230, 1200, 2500
local KEEP = 40
local BLOODY = { wind = true, blood = true }
local AGAIN = { queue_full = true, timeout = true, busy = true, queue_stalled = true }

local read_at, dirty = -math.huge, true
local known, on_save = {}, nil

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

Smith.call = call

function Smith.say(kind, text)
    Smith.note = { kind = kind, text = text, at = core.get_update_time() }
end

function Smith.setup(saved, save)
    known, on_save = saved.flags or {}, save
    Smith.log, Smith.spent, Smith.vials, Smith.winds = saved.log or {}, saved.spent or 0, saved.vials or 0, saved.winds or 0
end

function Smith.export()
    return { flags = known, log = Smith.log, spent = Smith.spent, vials = Smith.vials, winds = Smith.winds }
end

local function flags_of(ring)
    return ring and known[ring.key] or {}
end

function Smith.touch()
    dirty = true
end

local function record(text, kind)
    table.insert(Smith.log, 1, { at = os.time(), text = text, kind = kind })
    Smith.log[KEEP + 1] = nil
end

function Smith.count(id)
    return Smith.bag and Smith.bag[id] or 0
end

local function look(row, place)
    return Recipe.read(row, (call(core.inventory.get_item_stats, row, { inventory = place })))
end

local function read_bag()
    local rows = call(core.inventory.get_items, "main", { details = true })
    if type(rows) ~= "table" then return nil end
    local bag, active = {}, {}
    for _, r in ipairs(rows) do
        if r.id then
            bag[r.id] = (bag[r.id] or 0) + (r.stack or 1)
            if Recipe.crafting_omen(r.id) then
                if r.toggled == true then active[r.id] = true end
            end
        end
    end
    Smith.bag, Smith.active = bag, active
    return rows
end

local function settle(rings)
    local marked, fresh = false, nil
    for i, r in ipairs(rings) do
        if r.mark then marked = true end
        if r.fractured and BLOODY[r.fractured.role] then
            if not Smith.seen[r.shape] and Smith.pending then fresh = i end
            Smith.seen[r.shape] = true
        end
    end
    if fresh then
        local r = rings[fresh]
        local won = r.wind ~= nil
        local got = Recipe.BLOOD[r.fractured.id] or r.fractured.text
        Smith.pending = marked
        Smith.vials += 1
        if won then Smith.winds += 1 end
        record("Reforged: " .. got, won and "success" or "error")
        Smith.say(won and "success" or "error", won and "+1 Wind! The hardest part is done." or "The vial gave " .. got .. ". This base is done.")
        on_save()
        return won and fresh or "lost"
    end
    if marked then Smith.pending = true end
    return nil
end

local function best_of(rings)
    local pick, best = nil, -1
    for i, r in ipairs(rings) do
        local s = Recipe.score(r)
        if s > best then pick, best = i, s end
    end
    return pick
end

local function follow(rings, old, running)
    if not old then return nil end
    local tests = {
        function(r) return r.sig == old.sig and r.x == old.x and r.y == old.y end,
        function(r) return r.sig == old.sig end,
        function(r) return r.key == old.key and r.x == old.x and r.y == old.y end,
        function(r) return running and r.x == old.x and r.y == old.y end,
        function(r) return old.wind ~= nil and r.key == old.key end,
    }
    for _, test in ipairs(tests) do
        for i, r in ipairs(rings) do
            if test(r) then return i end
        end
    end
    return nil
end

local function refresh(now)
    local age = now - read_at
    if age < READ_MS or not dirty and age < IDLE_MS then return end
    local rows = read_bag()
    if not rows then return end
    read_at, dirty = now, false
    local rings = {}
    local function add(list, place)
        for _, r in ipairs(list or {}) do
            if r.id == Recipe.BASE then
                local ring = look(r, place)
                ring.place = place
                rings[#rings + 1] = ring
            end
        end
    end
    add(rows, "main")
    if #rings == 0 or Smith.pending then add(call(core.inventory.get_items, BENCH, { details = true }), BENCH) end
    Smith.rings = rings
    local old = Smith.ring
    local landed = settle(rings)
    local pick = type(landed) == "number" and landed or landed ~= "lost" and follow(rings, old, Smith.run ~= nil) or nil
    if not pick then
        if old and (old.wind or old.veiled) and (Smith.well and Smith.well.open) then
            Smith.away = true
            return
        end
        pick = best_of(rings)
    end
    Smith.away = false
    if pick and rings[pick].place == "main" and not rings[pick].veiled then Smith.taken = nil end
    local new = pick and rings[pick] or nil
    Smith.ring, Smith.index, Smith.flags = new, pick, flags_of(new)
end

function Smith.accept()
    local ring = Smith.ring
    if not ring or Smith.run then return end
    Smith.flags.nocost = true
    known[ring.key] = Smith.flags
    on_save()
end

function Smith.cycle(by)
    if Smith.run or #Smith.rings < 2 then return end
    local i = ((Smith.index or 1) - 1 + by) % #Smith.rings + 1
    Smith.ring, Smith.index = Smith.rings[i], i
    Smith.flags = flags_of(Smith.ring)
end

local function finish(kind, text)
    Walk.stop()
    Smith.run = nil
    dirty = true
    if text then Smith.say(kind, text) end
end

function Smith.stop()
    if not Smith.run then return end
    if Smith.run.sent then
        Smith.run.halt = true
        Smith.run.text = "Finishing this orb"
    else
        finish("info", "Stopped.")
    end
end

local function name(id)
    return Recipe.NAME[id] or id
end

local function rows_in_stash(id)
    for _, r in ipairs(call(core.stash.get_loaded_items, { light = true }) or {}) do
        if r.id == id and r.list ~= "guild" then return r end
    end
    return nil
end

local function phase(run, to, text)
    run.phase, run.at, run.tries, run.asked, run.waiting = to, core.get_update_time(), 0, nil, nil
    if text then run.text = text end
end

function Smith.start(plan)
    if Smith.run or not Smith.ring then return end
    local run = { plan = plan, sig = Smith.ring.sig, x = Smith.ring.x, y = Smith.ring.y, ring = Smith.ring, used = 0, wanted = {} }
    for _, id in ipairs(plan.omens or {}) do run.wanted[id] = true end
    run.need = Recipe.needs(plan)
    run.greedy = plan.id == "tune"
    if plan.done then run.need[#run.need + 1] = { id = plan.orb, n = 1 } end
    Smith.run = run
    Smith.note = nil
    if plan.manual == "bench" then phase(run, "bench", "Walking to the bench") else phase(run, "fetch", "Getting the materials") end
end

local function short(run)
    for _, n in ipairs(run.need) do
        if Smith.count(n.id) < (run.plan.id == "tune" and not run.greedy and 1 or n.n) then return n.id end
    end
    return nil
end

local function run_fetch(run, now)
    local id = short(run)
    if id and run.greedy and Smith.count(id) > 0 and not rows_in_stash(id) then
        run.greedy = false
        id = short(run)
    end
    if not id then
        if run.plan.manual == "vial" then return finish("info", "The vial is in your inventory. Right click it, click the ring and pick the marked suffix.") end
        return phase(run, "omens", "Setting the omens")
    end
    if run.taking == id then
        if now - run.took < MOVE_MS then return end
        run.taking = nil
        run.tries += 1
        if run.tries >= 3 then return finish("error", name(id) .. " did not arrive in your inventory. Is it full?") end
    end
    if call(core.game_ui.is_open, "stash") ~= true then
        if now - run.at > OPEN_MS then return finish("error", "I need " .. name(id) .. " from your stash, but it did not open.") end
        if not run.asked or now - run.asked > OPEN_RETRY_MS then
            run.asked = now
            local ok, why = call(core.stash.open)
            if not ok and tostring(why):find("no_stash", 1, true) then return finish("error", "No stash close enough. Go to your hideout for " .. name(id) .. ".") end
        end
        run.text = "Opening your stash"
        return
    end
    local row = rows_in_stash(id)
    if not row then
        run.waiting = run.waiting or now
        if now - run.waiting > MOVE_MS then return finish("error", name(id) .. " is not in your inventory or a loaded stash tab.") end
        return
    end
    if not call(core.inventory.find_space, 1, 1, "main") then return finish("error", "Your inventory is full, make room for " .. name(id) .. ".") end
    run.text = "Taking " .. name(id)
    local ok = call(core.stash.withdraw, row, { tab = row.record and { record = row.record } or nil })
    run.taking, run.took = id, ok and now or now - MOVE_MS + 500
    dirty = true
end

local function omen_step(run, now, wanted)
    local rows = call(core.inventory.get_items, "main")
    if type(rows) ~= "table" then return false end
    local on, first, wrong = {}, {}, nil
    for _, r in ipairs(rows) do
        if r.id and Recipe.crafting_omen(r.id) then
            if r.toggled == nil then return false, "I cannot read whether " .. name(r.id) .. " is active, so I used nothing." end
            if r.toggled then
                if wanted[r.id] and not on[r.id] then on[r.id] = true else wrong = wrong or r end
            else
                first[r.id] = first[r.id] or r
            end
        end
    end
    local target = wrong
    for id in pairs(wanted) do
        if not target and not on[id] then
            target = first[id]
            if not target then return false, name(id) .. " is missing, so I used nothing." end
        end
    end
    if not target then return true end
    local state = target.id .. tostring(target.toggled)
    if run.toggling == state and now - run.toggled_at < OMEN_MS then return false end
    if run.toggling == state then
        run.tries += 1
        if run.tries >= 3 then return false, name(target.id) .. " did not switch, so I used nothing." end
    end
    run.toggling, run.toggled_at = state, now
    call(core.inventory.use, "main", target)
    return false
end

local function run_omens(run, now)
    local ready, why = omen_step(run, now, run.wanted)
    if why then return finish("error", why) end
    if not ready then return end
    run.toggling = nil
    if not run.plan.orb then
        dirty = true
        return finish("success", "The omen is active.")
    end
    phase(run, "strike", "Using " .. name(run.plan.orb))
end

local function ring_row(run)
    for _, r in ipairs(call(core.inventory.get_items, "main", { details = true }) or {}) do
        if r.id == Recipe.BASE and r.x == run.x and r.y == run.y then return r end
    end
    return nil
end

local function run_strike(run, now)
    if now - run.at < GAP_MS then return end
    local cursor = call(core.cursor.get)
    if type(cursor) == "table" and cursor.empty == false then
        run.text = "Put down the item on your cursor"
        return
    end
    local row = ring_row(run)
    if not row then return finish("error", "The ring moved, so I used nothing.") end
    if Recipe.read(row).sig ~= run.sig then return finish("error", "The ring changed in the meantime, so I used nothing.") end
    local orb = nil
    for _, r in ipairs(call(core.inventory.get_item_rows, "main") or {}) do
        if r.id == run.plan.orb then orb = r end
    end
    if not orb then
        if run.plan.id == "tune" and run.used > 0 then return finish("warning", "Out of Neural Catalysts, the quality is not full yet.") end
        return finish("error", name(run.plan.orb) .. " is missing, so I used nothing.")
    end
    run.before = 0
    for _, x in ipairs(call(core.inventory.get_item_rows, "main") or {}) do
        if x.id == run.plan.orb then run.before += x.stack or 1 end
    end
    local r, why = call(core.inventory.apply, "main", orb, "main", row, { queued = true })
    if not r then
        if AGAIN[tostring(why)] and run.tries < 5 then
            run.tries += 1
            run.at = now
            return
        end
        return finish("error", "The game refused " .. name(run.plan.orb) .. ": " .. tostring(why))
    end
    run.ticket, run.sent = r.ticket, now
    phase(run, "check")
end

local function same(a, b)
    return a.id == b.id and a.value == b.value
end

local function difference(old, new)
    local gone, came = {}, {}
    for _, side in ipairs({ "prefixes", "suffixes" }) do
        for _, m in ipairs(old[side]) do
            local found = false
            for _, n in ipairs(new[side]) do found = found or same(m, n) end
            if not found then gone[#gone + 1] = m end
        end
        for _, n in ipairs(new[side]) do
            local found = false
            for _, m in ipairs(old[side]) do found = found or same(m, n) end
            if not found then came[#came + 1] = n end
        end
    end
    return gone, came
end

local function outcome(run, new, cfg)
    local id = run.plan.id
    local _, came = difference(run.ring, new)
    local got = came[1] and came[1].text or "no new modifier"
    if id == "exalt" or id == "chaos" then
        local hit = new.regen and new.regen.tier >= cfg.regen
        return hit, hit and "Hit: " .. got or "Rolled: " .. got
    elseif id == "fill" then
        return new.mana ~= nil, (new.mana and "Hit: " or "Rolled: ") .. got
    elseif id == "essence" then
        return new.pct ~= nil, new.pct and "Locked in: " .. new.pct.text or "Rolled: " .. got
    elseif id == "bone" then
        return new.veiled ~= nil, new.veiled and "Desecrated. Reveal it at the Well of Souls." or "Rolled: " .. got
    elseif id == "light" or id == "annul" or id == "clear" or id == "room" or id == "strip" then
        return id ~= "annul" or new.regen ~= nil, "Removed: " .. (difference(run.ring, new)[1] or { text = "a modifier" }).text
    elseif id == "done" then
        return true, "The values are rolled again."
    end
    return true, "Rolled: " .. got
end

local function run_check(run, now, cfg)
    if run.ticket then
        local r, why = call(core.inventory.poll_message, run.ticket)
        if not r and why == "pending" then return end
        run.ticket = nil
        if not r then
            if AGAIN[tostring(why)] and run.tries < 5 then
                run.sent = nil
                return phase(run, "strike")
            end
            return finish("error", "The game did not send " .. name(run.plan.orb) .. ": " .. tostring(why))
        end
        run.at = now
    end
    local row = ring_row(run)
    local new = row and row.mods_complete ~= false and look(row, "main")
    local bag, left = call(core.inventory.get_item_rows, "main"), 0
    for _, x in ipairs(bag or {}) do
        if x.id == run.plan.orb then left += x.stack or 1 end
    end
    local eaten = bag ~= nil and left < run.before
    local tuning = run.plan.id == "tune"
    if not new or new.sig == run.sig and not (eaten and (tuning or now - run.at > SETTLE_MS)) then
        if now - run.at < (tuning and FULL_MS or ACCEPT_MS) then return end
        if tuning and new and (new.blur or new.quality >= Recipe.FULL) then
            known[new.key] = known[new.key] or {}
            known[new.key].tuned = true
            on_save()
            return finish("success", "The mana quality is already at its maximum.")
        end
        run.sent = nil
        run.note = { "error", "The game did not accept " .. name(run.plan.orb) .. " on this ring. Nothing changed." }
        run.wanted = {}
        return phase(run, "calm")
    end
    local flags = known[run.ring.key] or {}
    known[run.ring.key] = nil
    if tuning then flags.tuned = nil end
    if run.plan.id == "exalt" or run.plan.id == "fill" then flags.tuned = nil end
    if run.plan.id == "bone" then flags.boned = true end
    if run.plan.id == "light" then flags.boned = nil end
    known[new.key] = next(flags) and flags or nil
    run.used += 1
    local cost = Market.value(run.plan.orb, 1) or 0
    for id in pairs(run.wanted) do cost += Market.value(id, 1) or 0 end
    Smith.spent += cost
    run.sent = nil
    if run.plan.id == "tune" then
        run.ring, run.sig = new, new.sig
        Smith.ring, Smith.flags = new, flags
        if new.blur and run.used >= Recipe.FULL then
            flags.tuned = true
            known[new.key] = flags
        end
        if not Recipe.tuned(new, flags) and not run.halt then
            run.text = new.blur and "Raising the quality, " .. run.used .. " used" or "Mana quality " .. new.quality .. "%"
            return phase(run, "strike")
        end
        local done = Recipe.tuned(new, flags) and "The mana quality is full." or "Mana quality is at " .. new.quality .. "%."
        record(done, "success")
        on_save()
        return finish("success", done)
    end
    local good, text = outcome(run, new, cfg)
    Smith.ring, Smith.flags = new, flags
    Smith.last = { plan = run.plan.id, good = good, at = now, halt = run.halt }
    record(text, good and "success" or "error")
    on_save()
    run.note = { good and "success" or "warning", text }
    run.wanted = {}
    phase(run, "calm")
end

local function run_calm(run, now)
    if now - run.at < GAP_MS then return end
    local ready = omen_step(run, now, {})
    if ready or now - run.at > OMEN_MS * 3 then finish(run.note[1], run.note[2]) end
end

local function run_bench(run, now)
    if now - run.at > WALK_MS then return finish("error", "I could not get to the bench.") end
    local bench = (call(core.object_manager.get_entities, { path_contains = BENCH_PATH, max_distance = 500 }) or {})[1]
    if not bench then return finish("error", "No Reforging Bench here. Varric has one in your hideout or in Clearfell.") end
    local way = Walk.to(bench, now)
    if way == "blocked" then return finish("error", "Something blocks the way to the bench.") end
    if way ~= "there" or run.asked and now - run.asked < OPEN_RETRY_MS then return end
    if run.asked then return finish("info", "Put the ring in and press Reforge. I see the result on my own.") end
    call(core.game_ui.close_panels)
    local ctx = call(core.combat.get_context, { unattended = true })
    if not ctx then return end
    run.asked = now
    local r = call(core.combat.interact, bench, ctx, { queued = true })
    if r and r.instance_id then call(core.combat.release_skill, r.instance_id, { queued = true }) end
end

local function run_stock(run, now)
    if call(core.game_ui.is_open, "stash") ~= true then
        if now - run.at > OPEN_MS then return finish("error", "Your stash did not open.") end
        if not run.asked or now - run.asked > OPEN_RETRY_MS then
            run.asked = now
            local ok, why = call(core.stash.open)
            if not ok and tostring(why):find("no_stash", 1, true) then return finish("error", "No stash close enough. Go to your hideout first.") end
        end
        return
    end
    if not run.tabs then
        run.tabs, run.next = {}, now
        for _, t in ipairs(call(core.stash.get_tabs) or {}) do
            if not t.is_folder and t.record then run.tabs[#run.tabs + 1] = t.record end
        end
        run.total = #run.tabs
    end
    if now < run.next then return end
    while #run.tabs > 0 do
        run.text = "Reading your stash, " .. run.total - #run.tabs + 1 .. " of " .. run.total
        if call(core.stash.load_tab, { record = table.remove(run.tabs) }) then
            run.next = now + TAB_MS
            return
        end
    end
    if not run.settled then
        run.settled, run.next = true, now + SETTLE_MS
        return
    end
    Smith.stocked = true
    Market.touch()
    finish("success", "I know your materials now.")
end

function Smith.stock()
    if Smith.run then return end
    Smith.note = nil
    Smith.run = { plan = { id = "stock" }, wanted = {}, need = {} }
    phase(Smith.run, "stock", "Opening your stash")
end

local STEPS = { stock = run_stock, fetch = run_fetch, omens = run_omens, strike = run_strike, check = run_check, calm = run_calm, bench = run_bench }

function Smith.reveal(now)
    if Smith.pressed and now - Smith.pressed < 1500 then return end
    Smith.pressed = now
    local ok, why = call(core.abyss.unveil)
    if not ok then Smith.say("error", "The Well did not reveal: " .. tostring(why)) end
end

function Smith.reroll(now)
    if Smith.pressed and now - Smith.pressed < 1500 then return end
    Smith.pressed = now
    local ok, why = call(core.abyss.reroll_well)
    if not ok then Smith.say("error", "The Well did not reroll: " .. tostring(why)) end
end

function Smith.choose(index, text, now)
    if Smith.pressed and now - Smith.pressed < 1500 then return end
    Smith.pressed = now
    local ok, why = call(core.abyss.choose_well_mod, index)
    if ok then
        record("Took: " .. text, "info")
        Smith.taken = now
        Smith.say("success", "Taken. Put the ring back into your inventory.")
        on_save()
    else
        Smith.say("error", "The Well refused the choice: " .. tostring(why))
    end
end

function Smith.tick(now, cfg)
    local w = call(core.abyss.get_well_state)
    Smith.well = type(w) == "table" and w.open and w or nil
    if not Smith.well then Smith.taken = nil end
    refresh(now)
    if Smith.run then STEPS[Smith.run.phase](Smith.run, now, cfg) end
end

function Smith.leave()
    if Smith.run then finish("warning", "Stopped: you left the area.") end
    Walk.stop()
    dirty = true
end

return Smith
