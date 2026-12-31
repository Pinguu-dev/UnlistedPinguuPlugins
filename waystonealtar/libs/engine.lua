local Orbs = require("orbs")
local Walk = require("walk")

return function(Recipe, cfg, speed, stats)
    local E = { open = false, items = {}, stock = {}, need = {}, count = { roll = 0, done = 0, aside = 0, sort = 0 }, groups = {}, tabs = {}, moved = { done = 0, aside = 0 }, run = nil, scan = nil, ready = false, note = nil, events = {}, spent = {} }

    local OPEN_MS = 60000
    local OPEN_RETRY_MS = 4000
    local SCAN_MS = 20000
    local LOAD_RETRY_MS = 2500
    local SETTLE_MS = 700
    local REREAD_MS = 1500
    local ORB_WAIT_MS = 3000
    local ORB_RETRY_MS = 1500
    local MAX_FLIGHTS = 8
    local MAX_QUEUED = 4
    local MIN_RATE, MAX_RATE = 5, 60
    local SLOWER_MS = 1000
    local STRANGE_MS = 500
    local BURST_MS = 100
    local LOCK_MS = 3000
    local HELPERS = 5
    local HELPER_MIN = 40
    local FREE_CELLS = 5
    local PULL_MS = 1500
    local GIVE_MS = 6000
    local SHOW_MS = 450
    local MAX_REFUSED = 8
    local MAX_DUDS = 6
    local TABS_MS = 2000
    local TAB_MS = 8000
    local MOVE_MS = 2000
    local MAX_TRIES = 3
    local BAG = "main"

    local releasing = false
    local dirty, read_at = {}, {}
    local pages, stacks = {}, {}
    local locks, stack_dirty, stack_read = {}, {}, {}
    local steady = nil
    local loans = {}
    local event_n = 0
    local sources_at = -math.huge
    local all_dirty = true
    local by_key = {}
    local chaos_used, blocked, rolled = {}, {}, {}
    local tabs_at = -math.huge
    local strays, home, home_ids = {}, nil, {}
    local loose = {}

    local function call(fn, ...)
        local ok, r, why = pcall(fn, ...)
        if not ok then return nil, tostring(r) end
        return r, why
    end

    local function rows_of(v)
        return type(v) == "table" and v or {}
    end

    local function say(kind, text)
        E.note = { kind = kind, text = text, at = core.get_update_time() }
        core.log("Waystone Altar, " .. Recipe.many .. ": " .. text)
    end

    function E.changed()
        all_dirty = true
    end

    function E.stash_changed(record)
        dirty[record], stack_dirty[record] = true, true
        if not E.run then sources_at = -math.huge end
    end

    function E.bag_changed()
        stack_dirty[BAG] = true
        if not E.run then sources_at = -math.huge end
        if pages[BAG] then dirty[BAG] = true end
    end

    local function place_of(record)
        return record == BAG and BAG or { stash_tab = record }
    end

    local function bag_rows()
        local rows = call(core.inventory.get_items, BAG, { details = true })
        if type(rows) ~= "table" then return nil end
        local out = {}
        for _, row in ipairs(rows) do
            if row.class == Recipe.class then out[#out + 1] = row end
        end
        return out
    end

    local function read_bag(now)
        local rows = bag_rows()
        if not rows then return false end
        local list, known = {}, {}
        for _, row in ipairs(rows) do
            if strays[row.item_id] then
                known[row.item_id] = true
                list[#list + 1] = Recipe.read(row, BAG)
            end
        end
        strays = known
        pages[BAG], dirty[BAG], read_at[BAG] = list, nil, now
        all_dirty = true
        return true
    end

    local function page_states(states, parent)
        local out = {}
        for _, s in ipairs(states) do
            if s.parent == parent and (s.count or 0) > 0 then out[#out + 1] = s end
        end
        return out
    end

    local function read_page(record, now)
        if record == BAG then return read_bag(now) end
        local rows = call(core.stash.get_items, { record = record }, { details = true })
        if type(rows) ~= "table" then return false end
        local list = {}
        for _, row in ipairs(rows) do
            if row.class == Recipe.class then list[#list + 1] = Recipe.read(row, record) end
        end
        pages[record], dirty[record], read_at[record] = list, nil, now
        all_dirty = true
        return true
    end

    local function add_stack(out, record, row)
        local orb = Orbs.KEY_OF[row.id]
        if not orb then return end
        local s = { key = record .. ":" .. row.x .. ":" .. row.y .. ":" .. orb, cell = row.x .. ":" .. row.y, orb = orb, record = record, place = place_of(record), row = row, count = row.stack or 1 }
        out[record] = out[record] or {}
        table.insert(out[record], s)
        local lock = locks[s.key]
        if lock and (lock.id ~= row.item_id or lock.count ~= s.count) then
            if s.count < lock.count then steady = lock.id == row.item_id end
            locks[s.key] = nil
        end
    end

    local function count_stock()
        local stock, changed = {}, false
        for _, list in pairs(stacks) do
            for _, s in ipairs(list) do stock[s.orb] = (stock[s.orb] or 0) + s.count end
        end
        for _, o in ipairs(Orbs.LIST) do
            changed = changed or (stock[o.key] == nil) ~= (E.stock[o.key] == nil)
        end
        E.stock = stock
        if changed or not E.run then all_dirty = true end
    end

    local function read_stock(now, force)
        if not force and now - sources_at < REREAD_MS then return end
        sources_at = now
        local found = { [BAG] = {} }
        for _, row in ipairs(rows_of(call(core.stash.get_loaded_items, { light = true }))) do add_stack(found, row.record, row) end
        for _, row in ipairs(rows_of(call(core.inventory.get_item_rows, BAG))) do add_stack(found, BAG, row) end
        for record in pairs(found) do stack_dirty[record], stack_read[record] = nil, now end
        stacks = found
        count_stock()
    end

    local function refresh_stacks(now)
        local again = false
        for _, lock in pairs(locks) do
            if now - (stack_read[lock.record] or 0) > 300 then stack_dirty[lock.record] = true end
        end
        for record in pairs(stacks) do
            if stack_dirty[record] then
                local rows = nil
                if record == BAG then rows = call(core.inventory.get_item_rows, BAG) else rows = call(core.stash.get_item_rows, { record = record }) end
                if type(rows) == "table" then
                    stacks[record], stack_dirty[record], stack_read[record], again = {}, nil, now, true
                    for _, row in ipairs(rows) do add_stack(stacks, record, row) end
                end
            end
        end
        if again then count_stock() end
    end

    local function read_tabs(now)
        if now - tabs_at < TABS_MS then return end
        tabs_at = now
        local out = {}
        for _, s in ipairs(rows_of(call(core.stash.get_tab_state))) do
            if s.layout == "grid" and not s.hidden and not s.parent and s.name and not s.name:lower():find("remove%-only") then out[#out + 1] = { record = s.record, name = s.name } end
        end
        if #out == 0 then return end
        local changed = #out ~= #E.tabs
        for i, t in ipairs(out) do
            local old = E.tabs[i]
            changed = changed or old.record ~= t.record or old.name ~= t.name
        end
        if changed then
            E.tabs = out
            all_dirty = true
        end
    end

    function E.tab_index(choice)
        local named = nil
        for i, t in ipairs(E.tabs) do
            if choice and t.name == choice.name then
                if t.record == choice.record then return i end
                named = named or i
            end
        end
        return named
    end

    local function targets()
        if not Recipe.sorts or not cfg.sort.on then return nil, nil end
        return E.tabs[E.tab_index(cfg.sort.good)], E.tabs[E.tab_index(cfg.sort.bad)]
    end

    local function target_of(w, good, bad)
        local tab = nil
        if w.status == "done" then tab = good elseif w.status == "aside" and w.miss then tab = bad end
        return tab and tab.record ~= w.record and tab or nil
    end

    local function untouched(w)
        return not w.corrupted and (not w.identified or w.rarity == "normal" or w.rarity == "magic")
    end

    local function rebuild()
        all_dirty = false
        local items, groups = {}, {}
        local need = {}
        for _, o in ipairs(Orbs.LIST) do need[o.key] = 0 end
        local count = { roll = 0, done = 0, aside = 0, sort = 0 }
        local good, bad = targets()
        for record, list in pairs(pages) do
            local storage = good and good.record == record or bad and bad.record == record
            for _, w in ipairs(list) do
                local stored = not rolled[w.key] and (storage and w.rarity ~= "normal" or Recipe.fresh_only and loose[record] and not untouched(w))
                if not stored then groups[w.group] = (groups[w.group] or 0) + 1 end
                if not stored and (cfg[Recipe.group_key][w.group] or w.corrupted and rolled[w.key] or record == BAG) then
                    w.status, w.orb, w.why, w.miss = Recipe.judge(w, cfg, E.stock, chaos_used[w.key])
                    if blocked[w.key] then w.status, w.orb, w.why, w.miss = "aside", nil, blocked[w.key], nil end
                    if w.status == "roll" then Recipe.estimate(w, cfg, E.stock, need) end
                    if count[w.status] then count[w.status] += 1 end
                    if target_of(w, good, bad) then count.sort += 1 end
                    w.points = Recipe.points and Recipe.points(w, cfg)
                    items[#items + 1] = w
                end
            end
        end
        local order = { roll = 1, wait = 2, aside = 3, done = 4 }
        table.sort(items, function(a, b)
            if a.status ~= b.status then return order[a.status] < order[b.status] end
            if a.order ~= b.order then return a.order > b.order end
            if a.title ~= b.title then return a.title < b.title end
            if a.points ~= b.points then return (a.points or 0) > (b.points or 0) end
            if #a.mods ~= #b.mods then return #a.mods > #b.mods end
            return a.key < b.key
        end)
        by_key = {}
        for _, w in ipairs(items) do by_key[w.key] = w end
        E.items, E.groups, E.need, E.count = items, groups, need, count
    end

    function E.find(key)
        return by_key[key]
    end

    function E.short_of()
        for _, o in ipairs(Orbs.LIST) do
            if (E.need[o.key] or 0) > (E.stock[o.key] or 0) then return o end
        end
        return nil
    end

    local function release_interact()
        releasing = false
        for _, s in ipairs(rows_of(call(core.skill_book.get_skills))) do
            if tostring(s.id):find("Interact", 1, true) then call(core.combat.release_skill, s.skill_key or s.id, { queued = true }) end
        end
    end

    function E.load()
        if E.scan or E.run then return end
        E.note, E.last = nil, nil
        E.scan = { at = core.get_update_time(), phase = "open", asked = {}, text = "Opening the stash" }
    end

    local function end_scan(kind, text)
        Walk.stop()
        E.scan = nil
        if text then say(kind, text) end
    end

    local function run_scan(scan, now)
        if scan.phase == "open" then
            if E.open then
                Walk.stop()
                if releasing then release_interact() end
                scan.phase, scan.at, scan.text = "show", now, "Looking for your " .. Recipe.many
                return
            end
            if now - scan.at > OPEN_MS then
                if releasing then release_interact() end
                return end_scan("error", "The stash did not open.")
            end
            local way = Walk.to_stash(now)
            if way == "blocked" then return end_scan("error", "I cannot reach your stash, something is in the way.") end
            scan.text = way == "walking" and "Walking to your stash" or "Opening the stash"
            if way == "walking" or scan.tried and now - scan.tried <= OPEN_RETRY_MS then return end
            scan.tried = now
            local ok, why = call(core.stash.open)
            if ok then
                releasing = true
            elseif why == "no_stash_nearby" then
                end_scan("error", "There is no stash nearby.")
            end
            return
        end
        if not E.open then return end_scan("warning", "The stash was closed.") end
        if now - scan.at > SCAN_MS then return end_scan("error", "Your " .. Recipe.many .. " did not load.") end
        local states = rows_of(call(core.stash.get_tab_state))
        if #states == 0 then return end
        if not scan.parents then
            scan.parents, scan.ids, scan.at_parent = Recipe.parents(states), {}, 1
            local problem = Recipe.problem(scan.parents)
            if problem then return end_scan("error", problem) end
            for _, s in ipairs(scan.parents) do scan.ids[s.record] = true end
            home, home_ids = scan.parents[1] and scan.parents[1].record, scan.ids
            loose = {}
            for _, s in ipairs(states) do loose[s.record] = s.layout == "grid" and not s.parent end
        end
        local parent = scan.parents[scan.at_parent]
        if parent then
            local live = nil
            for _, s in ipairs(states) do
                if s.record == parent.record then live = s end
            end
            if not live or not live.shown then
                if not scan.shown_at or now - scan.shown_at > SETTLE_MS then
                    scan.shown_at = now
                    call(core.stash.show_tab, { record = parent.record }, { queued = true })
                end
                return
            end
            scan.seen_at = scan.seen_at or now
            local waited = now - scan.seen_at
            if waited > SETTLE_MS and #page_states(states, parent.record) > 0 or waited > SETTLE_MS * 3 then
                scan.at_parent += 1
                scan.seen_at, scan.shown_at = nil, nil
            end
            return
        end
        if scan.phase == "show" then scan.phase, scan.since = "load", now end
        local wanted, left = {}, 0
        for _, s in ipairs(states) do
            local orbs = not s.hidden and not s.parent and (s.layout == "slots" or s.layout == "grid")
            if (s.count or 0) > 0 and (orbs or Recipe.holds(s, scan.ids)) then wanted[#wanted + 1] = s end
        end
        for _, s in ipairs(wanted) do
            if not s.loaded and not scan.asked[s.record .. "x"] then
                left += 1
                local a = scan.asked[s.record]
                if not a or now - a.at > LOAD_RETRY_MS then
                    a = a or { n = 0 }
                    a.n, a.at = a.n + 1, now
                    scan.asked[s.record] = a
                    local _, why = call(core.stash.load_tab, { record = s.record })
                    if why == "not_loadable" or a.n > 3 then scan.asked[s.record .. "x"] = true end
                    break
                end
            end
        end
        scan.text = "Reading your stash, " .. #wanted - left .. " of " .. #wanted
        if left > 0 or now - scan.since < SETTLE_MS then return end
        if not scan.queue then
            pages, chaos_used, blocked, rolled = {}, {}, {}, {}
            E.moved = { done = 0, aside = 0 }
            if Recipe.refresh then Recipe.refresh() end
            scan.queue = {}
            for _, s in ipairs(wanted) do
                if s.loaded and Recipe.holds(s, scan.ids) then scan.queue[#scan.queue + 1] = s.record end
            end
        end
        local record = table.remove(scan.queue)
        if record then
            scan.text = "Checking your " .. Recipe.many
            if read_page(record, now) and #pages[record] == 0 then pages[record] = nil end
            return
        end
        if next(strays) then read_page(BAG, now) end
        sources_at = -math.huge
        read_stock(now)
        E.ready = true
        if next(pages) then end_scan() else end_scan("info", "No " .. Recipe.many .. " found in your stash.") end
    end

    local function finish(kind, text)
        local run = E.run
        if run then
            if next(run.loans) then text ..= " Some orbs are still in your inventory." end
            local ms = core.get_update_time() - run.began
            if run.only then stats.keep() else stats.run(run, ms) end
            if run.orbs > 0 then E.last = { kind = kind, text = text, done = run.done, aside = run.aside, orbs = run.orbs, ms = ms, best = run.best, at = core.get_update_time() } end
        end
        E.run = nil
        all_dirty = true
        say(kind, text)
    end

    local function summary(run)
        local text = run.only_sort and "" or run.done .. " finished, " .. run.aside .. " set aside."
        if run.moved > 0 or run.only_sort then text ..= (text == "" and "" or " ") .. run.moved .. " moved." end
        if run.stayed > 0 then text ..= " " .. run.stayed .. " stayed: " .. run.stay_why .. "." end
        return text
    end

    function E.stop()
        local run = E.run
        if E.scan then
            if releasing then release_interact() end
            Walk.stop()
            E.scan = nil
        elseif run then
            run.stopping = true
            run.text = "Finishing the last orbs"
        end
    end

    local function new_run(total)
        E.note, E.last, E.spent = nil, nil, {}
        E.run = {
            done = 0, aside = 0, total = total, duds = 0, refused = 0, next_at = 0, next_send = 0, shown_at = -math.huge, text = "Starting", current = nil,
            moved = 0, stayed = 0, skip = {}, no_room = {}, flights = {}, open = {}, waits = {}, short = {}, loans = loans, tries = {}, waiting = false,
            began = core.get_update_time(), orbs = 0, answer = 0, lost = 0,
        }
    end

    local function lost_tab()
        if not Recipe.sorts or not cfg.sort.on then return false end
        for _, choice in ipairs({ cfg.sort.good or false, cfg.sort.bad or false }) do
            if choice and not E.tab_index(choice) then
                say("error", "The tab " .. choice.name .. " is gone. Pick another one under When finished.")
                return true
            end
        end
        return false
    end

    function E.sort()
        if E.run or E.scan or not E.ready or not E.open or E.count.sort == 0 or lost_tab() then return end
        new_run(E.count.sort)
        E.run.only_sort = true
    end

    local function first_ones(limit)
        local only, n = {}, 0
        for _, stocked in ipairs({ true, false }) do
            for _, w in ipairs(E.items) do
                if n >= limit then return only, n end
                if w.status == "roll" and not only[w.key] and ((E.stock[w.orb] or 0) > 0) == stocked then
                    only[w.key] = true
                    n += 1
                end
            end
        end
        return only, n
    end

    function E.start(limit)
        if E.run or E.scan or not E.ready or not E.open or lost_tab() then return end
        if E.count.roll == 0 then return say("info", "Every " .. Recipe.one .. " already matches your goal.") end
        if not limit then return new_run(E.count.roll) end
        local only, n = first_ones(limit)
        new_run(n)
        E.run.only = only
    end

    local function skipped(run, w)
        return run.only ~= nil and not run.only[w.key]
    end

    function E.rate()
        return math.clamp(speed.auto and speed.learned or speed.rate, MIN_RATE, MAX_RATE)
    end

    function E.speed_now()
        local run = E.run
        local ms = run and core.get_update_time() - run.began or 0
        return ms > 1000 and run.orbs > 0 and run.orbs * 1000 / ms or nil
    end

    function E.dropped()
        if E.run and E.run.orbs > 0 and speed.auto then speed.learned = math.max(MIN_RATE, speed.learned * 0.5) end
        E.area_changed()
    end

    local function lanes()
        return math.clamp(math.ceil(E.rate() / 5), 1, MAX_FLIGHTS)
    end

    local function helpers()
        return math.clamp(lanes() - 2, 0, HELPERS)
    end

    local function faster(run)
        if speed.auto and run.throttled then speed.learned = math.min(MAX_RATE, speed.learned + 0.5) end
        run.throttled = false
    end

    local function slower(run, now)
        if not speed.auto or now - (run.slowed_at or -math.huge) < SLOWER_MS then return end
        run.slowed_at = now
        speed.learned = math.max(MIN_RATE, speed.learned * 0.6)
    end

    local function event(kind, w, orb)
        event_n += 1
        E.events[#E.events + 1] = { n = event_n, kind = kind, key = w.key, item = w, orb = orb, at = core.get_update_time() }
        if #E.events > 48 then table.remove(E.events, 1) end
        local rating = kind == "done" and Recipe.rating and Recipe.rating(w, cfg)
        local run = E.run
        if rating and run and (not run.best or rating > run.best.rating) then run.best = { item = w, rating = rating } end
    end

    local function set_aside(w, why)
        blocked[w.key] = why
        all_dirty = true
    end

    local function find_stray(sent, now)
        for _, row in ipairs(bag_rows() or {}) do
            if row.corrupted and not sent.bag[row.item_id] then
                strays[row.item_id] = true
                read_page(BAG, now)
                for _, w in ipairs(pages[BAG] or {}) do
                    if w.row.item_id == row.item_id then return w end
                end
            end
        end
        return nil
    end

    local function corrupted_ones()
        local known = {}
        for _, list in pairs(pages) do
            for _, w in ipairs(list) do
                if w.corrupted then known[w.key] = w.sig end
            end
        end
        return known
    end

    local function unread_pages()
        local out = {}
        for _, s in ipairs(rows_of(call(core.stash.get_tab_state))) do
            if (s.count or 0) > 0 and not pages[s.record] then out[s.record] = true end
        end
        return out
    end

    local function find_elsewhere(sent, now)
        if not sent.looked_at or now - sent.looked_at > 300 then
            sent.looked_at = now
            for _, s in ipairs(rows_of(call(core.stash.get_tab_state))) do
                if (s.count or 0) > 0 and not loose[s.record] and not pages[s.record] and not sent.unread[s.record] and Recipe.holds(s, home_ids) then
                    if s.loaded then
                        read_page(s.record, now)
                    else
                        sent.loading = true
                        call(core.stash.load_tab, { record = s.record })
                    end
                end
            end
        end
        for record, list in pairs(pages) do
            if record ~= BAG and not loose[record] then
                for _, w in ipairs(list) do
                    if w.corrupted and w.readable and sent.known[w.key] ~= w.sig then return w end
                end
            end
        end
        return nil
    end

    local function aim_at_tab()
        local rows = call(core.inventory.get_items, "cursor", { details = true })
        local row = type(rows) == "table" and rows[1]
        if not row then return nil end
        row.x, row.y = row.x or 0, row.y or 0
        local w = Recipe.read(row, "cursor")
        if not w.readable then return nil end
        w.status, w.orb, w.why, w.miss = Recipe.judge(w, cfg, E.stock, 0)
        local tab = target_of(w, targets())
        local cell = tab and call(core.inventory.find_space, 1, 1, { stash_tab = tab.record })
        return cell and { item = w, tab = tab, cell = cell } or nil
    end

    local function clear_cursor(run, sent, now)
        local cursor = call(core.cursor.get)
        local item = type(cursor) == "table" and not cursor.empty and cursor.item
        if not item or item.class ~= Recipe.class or not item.corrupted then return false end
        if sent.put_at and now - sent.put_at < MOVE_MS then return true end
        if sent.puts >= MAX_TRIES then
            finish("error", "The " .. Recipe.one .. " on your cursor could not be put into your inventory. " .. summary(run))
            return true
        end
        sent.direct = sent.puts == 0 and aim_at_tab() or nil
        sent.puts += 1
        sent.put_at, sent.at = now, now
        if sent.direct then
            run.text = "Moving to " .. sent.direct.tab.name
            call(core.inventory.place, { stash_tab = sent.direct.tab.record }, sent.direct.cell.x, sent.direct.cell.y)
            return true
        end
        run.text = "Taking it off your cursor"
        local cell = call(core.inventory.find_space, 1, 1, BAG)
        if cell then call(core.inventory.place, BAG, cell.x, cell.y) end
        return true
    end

    local function used(run, sent, live, now)
        run.duds, run.refused, run.tries[sent.key] = 0, 0, nil
        run.orbs += 1
        run.answer += now - sent.began
        faster(run)
        if live and sent.orb.key == "chaos" then
            chaos_used[sent.key] = (chaos_used[sent.key] or 0) + 1
            stats.chaos(chaos_used[sent.key] == 1, Recipe.good(live, cfg))
        elseif live and sent.orb.key == "vaal" then
            stats.vaal(Recipe.good(sent.item, cfg), Recipe.good(live, cfg), live.order > sent.item.order)
        end
        run.open[sent.key] = nil
        E.spent[sent.orb.key] = (E.spent[sent.orb.key] or 0) + 1
        event("orb", live or sent.item, sent.orb.key)
        all_dirty = true
    end

    local function check_flight(run, sent, now)
        if sent.ticket then
            local r, why = call(core.inventory.poll_message, sent.ticket)
            if r then
                sent.ticket = nil
            elseif why ~= "pending" then
                run.refused += 1
                locks[sent.stack] = nil
                stack_dirty[sent.source], dirty[sent.record] = true, true
                if run.refused >= MAX_REFUSED then finish("error", "The game refuses to use the " .. sent.orb.name .. ": " .. tostring(why)) end
                return true
            else
                return false
            end
        end
        if dirty[sent.record] or now - (read_at[sent.record] or 0) > 300 then read_page(sent.record, now) end
        local live = nil
        for _, w in ipairs(pages[sent.record] or {}) do
            if w.key == sent.key and (w.base == sent.base or sent.orb.key == "vaal" and w.corrupted) then live = w end
        end
        if not live and sent.bag then
            if clear_cursor(run, sent, now) then return false end
            if sent.direct then
                local w = sent.direct.item
                used(run, sent, w, now)
                rolled[sent.key] = nil
                run[w.status] += 1
                run.moved += 1
                E.moved[w.status] += 1
                w.points = Recipe.points and Recipe.points(w, cfg)
                event(w.status, w)
                return true
            end
            live = find_stray(sent, now) or find_elsewhere(sent, now)
        end
        local moved = not live and sent.orb.key == "vaal"
        local waited = now - sent.at >= (sent.loading and TAB_MS or sent.bag and ORB_WAIT_MS or ORB_RETRY_MS)
        if live and live.readable and live.sig ~= sent.sig or moved and waited then
            used(run, sent, live, now)
            if live then
                if live.key ~= sent.key then rolled[sent.key], blocked[live.key], run.skip[live.key] = nil, nil, nil end
                rolled[live.key], run.open[live.key] = true, true
                if run.current == sent.key then run.current = live.key end
            end
            if moved then
                rolled[sent.key] = nil
                run.aside += 1
                run.stayed += 1
                run.stay_why = "a Vaal Orb changed the tier and I could not find them again"
                event("aside", sent.item)
            end
            return true
        end
        if not waited then return false end
        run.duds += 1
        run.lost += 1
        slower(run, now)
        run.tries[sent.key] = (run.tries[sent.key] or 0) + 1
        locks[sent.stack] = nil
        stack_dirty[sent.source] = true
        if not live or run.tries[sent.key] >= 2 then
            set_aside(sent.item, live and "The orb changed nothing" or "Moved away")
            run.open[sent.key] = nil
            run.aside += 1
            event("aside", sent.item)
        end
        if run.duds >= MAX_DUDS then finish("error", "Orbs had no effect " .. MAX_DUDS .. " times in a row, so I stopped. " .. summary(run)) end
        return true
    end

    local function go_home(w)
        return w.record == BAG and home and { item = w, back = true, tries = 0 } or nil
    end

    local function end_move(run, now, why)
        local w = run.move.item
        run.move = why and go_home(w) or nil
        if why then
            run.stayed += 1
            run.stay_why = why
            dirty[w.record] = true
            run.skip[w.key] = true
        else
            run.moved += 1
            rolled[w.key], blocked[w.key], chaos_used[w.key] = nil, nil, nil
            dirty[w.record] = true
        end
        if run.only_sort then
            if w.status == "done" then run.done += 1 else run.aside += 1 end
        end
        all_dirty = true
    end

    local function retry_move(run, now, step, why)
        local m = run.move
        m.tries += 1
        if step == "find" and m.step == "carry" then
            E.moved[m.item.status] -= 1
            dirty[m.item.record] = true
        end
        m.step, m.at = step, now
        if m.tries >= MAX_TRIES then
            if step == "find" then return end_move(run, now, why) end
            if m.home then return finish("error", "The " .. Recipe.one .. " on your cursor could not be put down. " .. summary(run)) end
            m.home, m.tries = why, 0
        end
    end

    local function put_down(run, now)
        local m = run.move
        local record, x, y = m.item.record, m.item.x, m.item.y
        if not m.home then
            local cell = call(core.inventory.find_space, 1, 1, { stash_tab = m.tab.record })
            if cell then
                record, x, y = m.tab.record, cell.x, cell.y
            else
                m.home, m.tries = m.tab.name .. " has no room", 0
            end
        end
        local r, why = call(core.inventory.place, place_of(record), x, y)
        if r then
            m.step, m.at = "drop", now
        else
            retry_move(run, now, "carry", "the game refused it (" .. tostring(why) .. ")")
        end
    end

    local function run_back(run, now)
        local m = run.move
        run.text = "Putting it back into your stash"
        m.since = m.since or now
        local row = nil
        local rows = bag_rows()
        if not rows then return end
        for _, r in ipairs(rows) do
            if strays[r.item_id] and r.x == m.item.x and r.y == m.item.y then row = r end
        end
        if not row then
            for _, s in ipairs(rows_of(call(core.stash.get_tab_state))) do
                if s.loaded and not loose[s.record] and not pages[s.record] and Recipe.holds(s, home_ids) then pages[s.record], dirty[s.record] = {}, true end
            end
            read_page(BAG, now)
            run.move = nil
            return
        end
        if m.sent and now - m.sent < REREAD_MS then return end
        if m.tries >= MAX_TRIES or now - m.since > TAB_MS then
            run.move = nil
            run.skip[m.item.key] = true
            run.stayed += 1
            run.stay_why = "your Maps tab did not take them, they are in your inventory"
            return
        end
        local state = call(core.stash.get_tab_state, { record = home })
        if type(state) ~= "table" or not state.shown then
            if not m.asked or now - m.asked > SETTLE_MS then
                m.asked = now
                call(core.stash.show_tab, { record = home }, { queued = true })
            end
            return
        end
        m.sent = now
        m.tries += 1
        call(core.stash.deposit, row, { affinity = false })
    end

    local function strange_item(run, now)
        local m = run.move
        m.strange_at = m.strange_at or now
        if now - m.strange_at >= STRANGE_MS then finish("error", "Something else ended up on your cursor, so I stopped. " .. summary(run)) end
    end

    local function run_move(run, now)
        local m = run.move
        if now < run.next_at then return end
        local cursor = call(core.cursor.get)
        if type(cursor) ~= "table" then return end
        if run.stopping and (m.back and not cursor.empty or not m.back and m.step == "find" and (m.item.record ~= BAG or not cursor.empty)) then
            run.move = nil
            run.skip[m.item.key] = true
            return
        end
        if m.back then
            if cursor.empty then run_back(run, now) else run.text = "Put down the item on your cursor" end
        elseif m.step == "drop" then
            if cursor.empty then
                if m.home then
                    E.moved[m.item.status] -= 1
                    if m.item.record == BAG then
                        for _, row in ipairs(bag_rows() or {}) do
                            if row.x == m.item.x and row.y == m.item.y then strays[row.item_id] = true end
                        end
                    end
                end
                return end_move(run, now, m.home)
            end
            if cursor.item and cursor.item.id ~= m.item.base then return strange_item(run, now) end
            m.strange_at = nil
            if now - m.at > MOVE_MS then retry_move(run, now, "carry", m.tab.name .. " did not take it") end
        elseif m.step == "carry" then
            if cursor.empty then
                if now - m.at > MOVE_MS then retry_move(run, now, "find", "the game did not pick it up") end
            elseif cursor.item and cursor.item.id == m.item.base then
                m.strange_at = nil
                put_down(run, now)
            else
                strange_item(run, now)
            end
        else
            if not cursor.empty then
                run.text = "Put down the item on your cursor"
                return
            end
            run.text = "Moving to " .. m.tab.name
            if run.no_room[m.tab.record] then return end_move(run, now, run.no_room[m.tab.record]) end
            m.since = m.since or now
            local state = call(core.stash.get_tab_state, { record = m.tab.record })
            if type(state) ~= "table" or not state.loaded then
                if now - m.since > TAB_MS then
                    run.no_room[m.tab.record] = m.tab.name .. " did not load"
                elseif not m.asked or now - m.asked > LOAD_RETRY_MS then
                    if m.asked then call(core.stash.show_tab, { record = m.tab.record }, { queued = true }) else call(core.stash.load_tab, { record = m.tab.record }) end
                    m.asked = now
                end
                return
            end
            local cell, why = call(core.inventory.find_space, 1, 1, { stash_tab = m.tab.record })
            if not cell then
                if why == nil or now - m.since > TAB_MS then run.no_room[m.tab.record] = m.tab.name .. (why and " could not be read" or " is full") end
                return
            end
            if dirty[m.item.record] and not read_page(m.item.record, now) then return end
            local live = nil
            for _, w in ipairs(pages[m.item.record] or {}) do
                if w.key == m.item.key and w.base == m.item.base and w.sig == m.item.sig then live = w end
            end
            if not live then return end_move(run, now, "it was moved by hand") end
            local r, refused = call(core.inventory.lift, place_of(live.record), live.row)
            if r then
                m.step, m.at = "carry", now
                local list = pages[live.record]
                table.remove(list, table.find(list, live))
                E.moved[m.item.status] += 1
                event("move", m.item)
                all_dirty = true
            else
                dirty[live.record] = true
                run.next_at = now + 400
                retry_move(run, now, "find", "the game refused it (" .. tostring(refused) .. ")")
            end
        end
    end

    local function run_sort(run, now)
        if run.stopping then return finish("info", "Stopped. " .. summary(run)) end
        if now < run.next_at then return end
        local good, bad = targets()
        for _, w in ipairs(E.items) do
            local tab = not run.skip[w.key] and target_of(w, good, bad)
            if tab then
                run.move = { item = w, tab = tab, step = "find", tries = 0 }
                return
            end
        end
        finish(run.stayed == 0 and "success" or "warning", summary(run))
    end

    local function pending(run, orb)
        local n = 0
        for _, sent in ipairs(run.flights) do
            if sent.orb.key == orb then n += 1 end
        end
        return n
    end

    local function in_flight(run, key)
        for _, sent in ipairs(run.flights) do
            if sent.key == key then return true end
        end
        return false
    end

    local function settle(run, now)
        run.waiting = false
        for key in pairs(run.open) do
            local w = by_key[key]
            if in_flight(run, key) then
                continue
            elseif not w then
                run.open[key] = nil
                run.aside += 1
            elseif w.status == "wait" then
                run.waiting = true
                run.waits[key] = run.waits[key] or now
                dirty[w.record] = true
                if now - run.waits[key] >= ORB_WAIT_MS then set_aside(w, "Not readable") end
            elseif w.status ~= "roll" then
                run.open[key], run.waits[key] = nil, nil
                run[w.status] += 1
                event(w.status, w)
            else
                run.waits[key] = nil
            end
        end
    end

    local function pick_move(run, only_bag)
        local good, bad = targets()
        for _, w in ipairs(E.items) do
            local in_bag = w.record == BAG
            if (w.status == "done" or w.status == "aside") and (in_bag or not only_bag) and not run.skip[w.key] and not run.open[w.key] then
                local tab = rolled[w.key] and target_of(w, good, bad)
                run.move = tab and { item = w, tab = tab, step = "find", tries = 0 } or go_home(w)
                if run.move then return true end
            end
        end
        return false
    end

    local function locked(s, now)
        local lock = locks[s.key]
        return lock ~= nil and now - lock.at < LOCK_MS
    end

    local function lock_stack(s, now)
        locks[s.key] = { id = s.row.item_id, count = s.count, record = s.record, at = now }
    end

    local function free_stack(run, orb, now)
        for _, list in pairs(stacks) do
            for _, s in ipairs(list) do
                if s.orb == orb then
                    local out = 0
                    for _, sent in ipairs(run.flights) do
                        if sent.stack == s.key then out += 1 end
                    end
                    if steady and out < s.count or out == 0 and not locked(s, now) then return s end
                end
            end
        end
        return nil
    end

    local function check_pull(run, now)
        local pull = run.pull
        if not pull then return end
        local count, fresh = 0, {}
        for _, s in ipairs(stacks[BAG] or {}) do
            if s.orb == pull.orb then
                count += 1
                if not pull.cells[s.cell] then fresh[#fresh + 1] = s end
            end
        end
        if #fresh > 0 then
            for _, s in ipairs(fresh) do run.loans[s.cell] = { orb = s.orb, record = pull.record } end
            run.pull = nil
        elseif now - pull.at > PULL_MS then
            run.pull, run.no_pull = nil, true
        end
    end

    local function pull_stacks(run, now)
        if run.pull or run.no_pull or steady ~= false then return end
        local need = {}
        for _, w in ipairs(E.items) do
            if w.status ~= "roll" then break end
            if w.orb ~= "vaal" and not skipped(run, w) then need[w.orb] = (need[w.orb] or 0) + 1 end
        end
        for orb, n in pairs(need) do
            local have, big = 0, nil
            for record, list in pairs(stacks) do
                for _, s in ipairs(list) do
                    if s.orb == orb then
                        have += 1
                        if record ~= BAG and s.count > HELPER_MIN and not locked(s, now) then big = s end
                    end
                end
            end
            if big and n >= 3 and have <= math.min(helpers(), n - 1) and helpers() > 0 then
                if (call(core.inventory.get_free_cells, BAG) or 0) <= FREE_CELLS then return end
                local cells = {}
                for _, s in ipairs(stacks[BAG] or {}) do cells[s.cell] = true end
                local r = call(core.stash.withdraw, big.row, { tab = { record = big.record }, any_tab = true })
                if not r then
                    run.no_pull = true
                    return
                end
                lock_stack(big, now)
                run.pull = { orb = orb, record = big.record, cells = cells, at = now }
                return
            end
        end
    end

    local function give_back(run, now)
        if run.pull then return true end
        local left = {}
        for _, s in ipairs(stacks[BAG] or {}) do
            local loan = run.loans[s.cell]
            if loan and loan.orb == s.orb then left[s.cell] = s end
        end
        for cell in pairs(run.loans) do
            if not left[cell] then run.loans[cell] = nil end
        end
        local cell, loan = next(run.loans)
        if not cell or run.gave_up then return false end
        local cursor = call(core.cursor.get)
        run.give_at = run.give_at or now
        if type(cursor) == "table" and cursor.empty == false or now - run.give_at > GIVE_MS then
            run.gave_up = true
            return false
        end
        run.text = "Putting the spare orbs back"
        local state = call(core.stash.get_tab_state, { record = loan.record })
        if type(state) ~= "table" or not state.shown then
            if not run.asked_at or now - run.asked_at > SETTLE_MS then
                run.asked_at = now
                call(core.stash.show_tab, { record = loan.record }, { queued = true })
            end
            return true
        end
        for at, l in pairs(run.loans) do
            if l.record == loan.record and (not l.sent or now - l.sent > REREAD_MS) then
                l.sent = now
                call(core.stash.deposit, left[at].row, { affinity = false })
                break
            end
        end
        return true
    end

    local function send(run, w, now)
        local orb = Orbs.ORB[w.orb]
        if (E.stock[w.orb] or 0) == 0 then
            if pending(run, w.orb) > 0 then return "skip" end
            read_stock(now, true)
            if (E.stock[w.orb] or 0) == 0 then run.short[w.orb] = "You are out of " .. orb.name .. ". " end
            all_dirty = true
            return "stop"
        end
        local cap = cfg.caps[w.orb] or 0
        if cap > 0 and (E.spent[w.orb] or 0) + pending(run, w.orb) >= cap then
            if pending(run, w.orb) == 0 then run.short[w.orb] = "Your limit of " .. cap .. " " .. orb.name .. " is reached. " end
            return "skip"
        end
        local source = free_stack(run, w.orb, now)
        if not source then return "skip" end
        local bag, known, unread = nil, nil, nil
        if w.orb == "vaal" then
            local cell, full = call(core.inventory.find_space, 1, 1, BAG)
            if not cell and full == nil then
                if next(run.loans) and not run.gave_up then
                    run.giving = true
                    return "stop"
                end
                finish("warning", "Your inventory is full. A Vaal Orb can drop a waystone there, so make room first. " .. summary(run))
                return "stop"
            end
            local rows = call(core.inventory.get_item_rows, BAG)
            if type(rows) ~= "table" then
                run.refused += 1
                run.next_at = now + 200
                if run.refused >= MAX_REFUSED then finish("error", "Your inventory could not be read. " .. summary(run)) end
                return "stop"
            end
            bag = {}
            for _, row in ipairs(rows) do
                if row.item_id then bag[row.item_id] = true end
            end
            known, unread = corrupted_ones(), unread_pages()
        end
        local r, why = call(core.inventory.apply, source.place, source.row, { stash_tab = w.record }, w.row, { queued = true })
        if not r then
            if why == "queue_full" then return "stop" end
            run.refused += 1
            run.next_at = now + 100
            stack_dirty[source.record], dirty[w.record] = true, true
            if run.refused >= MAX_REFUSED then finish("error", "The game refuses to use the " .. orb.name .. ": " .. tostring(why)) end
            return "stop"
        end
        lock_stack(source, now)
        run.flights[#run.flights + 1] = { key = w.key, record = w.record, base = w.base, sig = w.sig, orb = orb, at = now, began = now, ticket = r.ticket, item = w, bag = bag, known = known, unread = unread, puts = 0, stack = source.key, source = source.record }
        run.open[w.key] = true
        run.next_send = math.max(run.next_send, now - BURST_MS) + 1000 / E.rate()
        run.text = "Using " .. orb.name
        if not run.current or now - run.shown_at >= SHOW_MS then run.current, run.shown_at = w.key, now end
        event("throw", w, w.orb)
        return "sent"
    end

    local function queued(run)
        local n = 0
        for _, sent in ipairs(run.flights) do
            if sent.ticket then n += 1 end
        end
        return n
    end

    local function send_orbs(run, now)
        if run.flights[1] and run.flights[1].bag then return end
        local held = call(core.cursor.get)
        if type(held) == "table" and held.empty == false then
            if #run.flights == 0 then run.text = "Put down the item on your cursor" end
            return
        end
        local vaal, taken = nil, {}
        for _, w in ipairs(E.items) do
            if w.status ~= "roll" then break end
            if not run.short[w.orb] and not taken[w.orb] and not skipped(run, w) and not in_flight(run, w.key) then
                if w.orb == "vaal" then
                    vaal = vaal or w
                else
                    if now < run.next_send or #run.flights >= lanes() then
                        run.throttled = true
                        return
                    end
                    if queued(run) >= MAX_QUEUED then return end
                    local result = send(run, w, now)
                    if result == "stop" then return end
                    taken[w.orb] = result == "skip" or nil
                end
            end
        end
        if #run.flights > 0 or run.waiting then return end
        for orb in pairs(taken) do
            if not run.short[orb] then return end
        end
        if vaal then
            if now >= run.next_send then send(run, vaal, now) end
            return
        end
        if pick_move(run, false) or give_back(run, now) then return end
        local short = ""
        for _, text in pairs(run.short) do short ..= text end
        finish(run.stayed == 0 and short == "" and "success" or "warning", (short == "" and "All done: " or short) .. summary(run))
    end

    local function run_roll(run, now)
        local i = 1
        while i <= #run.flights do
            if check_flight(run, run.flights[i], now) then table.remove(run.flights, i) else i += 1 end
            if E.run ~= run then return end
        end
        if all_dirty then rebuild() end
        settle(run, now)
        check_pull(run, now)
        if #run.flights == 0 then
            if pick_move(run, true) then return end
            if (run.stopping or run.giving) and give_back(run, now) then return end
            run.giving, run.give_at = false, nil
            if run.stopping then return finish("info", "Stopped. " .. summary(run)) end
        end
        if run.stopping or now < run.next_at then return end
        pull_stacks(run, now)
        send_orbs(run, now)
    end

    local function flying_to(record)
        for _, sent in ipairs(E.run and E.run.flights or {}) do
            if sent.record == record then return true end
        end
        return false
    end

    local function can_wait(record)
        if not E.run or not loose[record] then return false end
        local good, bad = targets()
        return good and good.record == record or bad and bad.record == record
    end

    local function advance(run, now)
        if run.only_sort then run_sort(run, now) else run_roll(run, now) end
    end

    function E.busy()
        return E.run ~= nil or E.scan ~= nil
    end

    function E.tick(now)
        E.open = call(core.game_ui.is_open, "stash") == true
        if Recipe.sorts then read_tabs(now) end
        if E.scan then run_scan(E.scan, now) end
        if E.run and not E.open then 
            local flight = E.run.flights[1]
            local held = E.run.move and E.run.move.step ~= "find" or flight and flight.bag
            finish("warning", "The stash was closed. " .. summary(E.run) .. (held and " Check your cursor and inventory for one " .. Recipe.one .. "." or ""))
        end
        if E.ready and E.open and not E.scan then
            for record in pairs(pages) do
                if dirty[record] and not flying_to(record) and not can_wait(record) then
                    read_page(record, now)
                    break
                end
            end
            if E.run then refresh_stacks(now) else read_stock(now) end
        end
        local run = E.run
        if run then
            if not run.move then
                advance(run, now)
            else
                run_move(run, now)
                if E.run == run and not run.move then
                    if all_dirty then rebuild() end
                    advance(run, now)
                    if E.run == run and run.move then run_move(run, now) end
                end
            end
        end
        if all_dirty then rebuild() end
    end

    function E.area_changed()
        if E.run then finish("warning", "Stopped: you left the area.") end
        Walk.stop()
        E.scan, E.ready, E.items, E.events = nil, false, {}, {}
        pages, stacks, dirty, chaos_used, blocked, rolled = {}, {}, {}, {}, {}, {}
        locks, stack_dirty, stack_read, steady, loans = {}, {}, {}, nil, {}
        strays = {}
        E.stock, releasing, all_dirty = {}, false, true
    end

    return E
end
