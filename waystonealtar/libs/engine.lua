local Orbs = require("orbs")

return function(Recipe, cfg)
    local E = { open = false, items = {}, stock = {}, need = {}, count = { roll = 0, done = 0, aside = 0 }, groups = {}, run = nil, scan = nil, ready = false, note = nil, events = {}, spent = {} }

    local OPEN_MS = 15000
    local OPEN_RETRY_MS = 4000
    local SCAN_MS = 20000
    local LOAD_RETRY_MS = 2500
    local SETTLE_MS = 700
    local REREAD_MS = 1500
    local ORB_WAIT_MS = 3000
    local GAP_MS = 150
    local MAX_DUDS = 2

    local releasing = false
    local dirty, read_at = {}, {}
    local pages, sources = {}, {}
    local sources_at = -math.huge
    local all_dirty = true
    local chaos_used, blocked = {}, {}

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
        dirty[record] = true
        sources_at = -math.huge
    end

    function E.bag_changed()
        sources_at = -math.huge
    end

    local function page_states(states, parent)
        local out = {}
        for _, s in ipairs(states) do
            if s.parent == parent and (s.count or 0) > 0 then out[#out + 1] = s end
        end
        return out
    end

    local function read_page(record, now)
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

    local function read_stock(now)
        if now - sources_at < REREAD_MS then return end
        sources_at = now
        local stock, found = {}, {}
        local function take(rows, place)
            for _, row in ipairs(rows_of(rows)) do
                local key = Orbs.KEY_OF[row.id]
                if key then
                    stock[key] = (stock[key] or 0) + (row.stack or 1)
                    found[key] = found[key] or { row = row, place = place or { stash_tab = row.record } }
                end
            end
        end
        take(call(core.stash.get_loaded_items, { light = true }))
        take(call(core.inventory.get_item_rows, "main"), "main")
        E.stock, sources = stock, found
        all_dirty = true
    end

    local function rebuild()
        all_dirty = false
        local items, groups = {}, {}
        local need = {}
        for _, o in ipairs(Orbs.LIST) do need[o.key] = 0 end
        local count = { roll = 0, done = 0, aside = 0 }
        for _, list in pairs(pages) do
            for _, w in ipairs(list) do
                groups[w.group] = (groups[w.group] or 0) + 1
                if cfg[Recipe.group_key][w.group] then
                    w.status, w.orb, w.why = Recipe.judge(w, cfg, E.stock, chaos_used[w.key])
                    if blocked[w.key] then w.status, w.orb, w.why = "aside", nil, blocked[w.key] end
                    if w.status == "roll" then Recipe.estimate(w, cfg, E.stock, need) end
                    if count[w.status] then count[w.status] += 1 end
                    items[#items + 1] = w
                end
            end
        end
        local order = { roll = 1, wait = 2, aside = 3, done = 4 }
        table.sort(items, function(a, b)
            if a.status ~= b.status then return order[a.status] < order[b.status] end
            if a.order ~= b.order then return a.order > b.order end
            if a.title ~= b.title then return a.title < b.title end
            if #a.mods ~= #b.mods then return #a.mods > #b.mods end
            return a.key < b.key
        end)
        E.items, E.groups, E.need, E.count = items, groups, need, count
    end

    function E.find(key)
        for _, w in ipairs(E.items) do
            if w.key == key then return w end
        end
        return nil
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
        E.note = nil
        E.scan = { at = core.get_update_time(), phase = "open", asked = {}, text = "Opening the stash" }
    end

    local function end_scan(kind, text)
        E.scan = nil
        if text then say(kind, text) end
    end

    local function run_scan(scan, now)
        if scan.phase == "open" then
            if E.open then
                if releasing then release_interact() end
                scan.phase, scan.at, scan.text = "show", now, "Looking for your " .. Recipe.many
            elseif now - scan.at > OPEN_MS then
                if releasing then release_interact() end
                end_scan("error", "The stash did not open. Stand near your stash and try again.")
            elseif not scan.tried or now - scan.tried > OPEN_RETRY_MS then
                scan.tried = now
                local ok, why = call(core.stash.open)
                if ok then
                    releasing = true
                elseif why == "no_stash_nearby" then
                    end_scan("error", "There is no stash nearby.")
                end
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
            pages, chaos_used, blocked = {}, {}, {}
            if Recipe.refresh then Recipe.refresh() end
            scan.queue = {}
            for _, s in ipairs(wanted) do
                if s.loaded and Recipe.holds(s, scan.ids) then scan.queue[#scan.queue + 1] = s.record end
            end
        end
        local record = table.remove(scan.queue)
        if record then
            scan.text = "Sorting your " .. Recipe.many
            if read_page(record, now) and #pages[record] == 0 then pages[record] = nil end
            return
        end
        sources_at = -math.huge
        read_stock(now)
        E.ready = true
        if next(pages) then end_scan() else end_scan("info", "No " .. Recipe.many .. " found in your stash.") end
    end

    local function finish(kind, text)
        E.run = nil
        all_dirty = true
        say(kind, text)
    end

    local function summary(run)
        return run.done .. " finished, " .. run.aside .. " set aside."
    end

    function E.stop()
        local run = E.run
        if E.scan then
            if releasing then release_interact() end
            E.scan = nil
        elseif run and run.sent then
            run.stopping = true
            run.text = "Finishing this orb"
        elseif run then
            finish("info", "Stopped. " .. summary(run))
        end
    end

    function E.start()
        if E.run or E.scan or not E.ready or not E.open then return end
        if E.count.roll == 0 then return say("info", "Every " .. Recipe.one .. " already matches your goal.") end
        E.note, E.spent = nil, {}
        E.run = { done = 0, aside = 0, total = E.count.roll, duds = 0, next_at = 0, text = "Starting", current = nil }
    end

    local function event(kind, w, orb, old)
        E.events[#E.events + 1] = { kind = kind, key = w.key, orb = orb, at = core.get_update_time(), from = old }
        if #E.events > 12 then table.remove(E.events, 1) end
    end

    local function set_aside(w, why)
        blocked[w.key] = why
        all_dirty = true
    end

    local function run_sent(run, now)
        local sent = run.sent
        if sent.ticket then
            local r, why = call(core.inventory.poll_message, sent.ticket)
            if r then
                sent.ticket = nil
            elseif why ~= "pending" then
                run.sent = nil
                run.next_at = now + GAP_MS
                run.refused = (run.refused or 0) + 1
                if run.refused >= 3 then finish("error", "The game refuses to use the " .. sent.orb.name .. ": " .. tostring(why)) end
                return
            else
                return
            end
        end
        if dirty[sent.record] or now - (read_at[sent.record] or 0) > 300 then read_page(sent.record, now) end
        local live = nil
        for _, w in ipairs(pages[sent.record] or {}) do
            if w.key == sent.key and w.base == sent.base then live = w end
        end
        local moved = not live and sent.orb.key == "vaal"
        if live and live.readable and live.sig ~= sent.sig or moved and now - sent.at > SETTLE_MS then
            run.sent, run.duds, run.refused = nil, 0, 0
            E.spent[sent.orb.key] = (E.spent[sent.orb.key] or 0) + 1
            if sent.orb.key == "chaos" then chaos_used[sent.key] = (chaos_used[sent.key] or 0) + 1 end
            run.next_at = now + GAP_MS
            sources_at = -math.huge
            event("orb", live or sent.item, sent.orb.key, sent.count)
            if moved then
                run.done += 1
                run.current = nil
            end
            all_dirty = true
            return
        end
        if now - sent.at < ORB_WAIT_MS then return end
        run.sent = nil
        run.duds += 1
        set_aside(sent.item, live and "The orb changed nothing" or "Moved away")
        run.aside += 1
        run.current = nil
        if run.duds >= MAX_DUDS then finish("error", "Orbs had no effect twice in a row, so I stopped. " .. summary(run)) end
    end

    local function run_roll(run, now)
        if run.sent then return run_sent(run, now) end
        if run.stopping then return finish("info", "Stopped. " .. summary(run)) end
        if now < run.next_at then return end
        local held = call(core.cursor.get)
        if type(held) == "table" and held.empty == false then
            run.text = "Put down the item on your cursor"
            return
        end
        local w = run.current and E.find(run.current)
        if w and w.status ~= "roll" then
            if w.status == "wait" then
                run.wait_at = run.wait_at or now
                dirty[w.record] = true
                if now - run.wait_at < ORB_WAIT_MS then return end
                set_aside(w, "Not readable")
            end
            run.wait_at = nil
            if w.status == "done" then run.done += 1 else run.aside += 1 end
            event(w.status, w)
            run.current = nil
            run.next_at = now + GAP_MS
            return
        end
        if not w then
            if run.current then run.done += 1 end
            run.current = nil
            for _, it in ipairs(E.items) do
                if it.status == "roll" then
                    w = it
                    break
                end
            end
            if not w then return finish("success", "All done: " .. summary(run)) end
            run.current = w.key
        end
        local orb = Orbs.ORB[w.orb]
        local source = sources[w.orb]
        if not source then return finish("warning", "You are out of " .. orb.name .. ". " .. summary(run)) end
        local cap = cfg.caps[w.orb] or 0
        if cap > 0 and (E.spent[w.orb] or 0) >= cap then return finish("warning", "Your limit of " .. cap .. " " .. orb.name .. " is reached. " .. summary(run)) end
        local r, why = call(core.inventory.apply, source.place, source.row, { stash_tab = w.record }, w.row, { queued = true })
        if r then
            run.sent = { key = w.key, record = w.record, base = w.base, sig = w.sig, orb = orb, at = now, ticket = r.ticket, item = w, count = #w.mods }
            run.text = "Using " .. orb.name
            event("throw", w, w.orb)
            return
        end
        run.refused = (run.refused or 0) + 1
        run.next_at = now + 400
        sources_at, dirty[w.record] = -math.huge, true
        if run.refused >= 5 then finish("error", "The game refuses to use the " .. orb.name .. ": " .. tostring(why)) end
    end

    function E.busy()
        return E.run ~= nil or E.scan ~= nil
    end

    function E.tick(now)
        E.open = call(core.game_ui.is_open, "stash") == true
        if E.scan then run_scan(E.scan, now) end
        if E.run and not E.open then finish("warning", "The stash was closed. " .. summary(E.run)) end
        if E.ready and E.open and not E.scan then
            for record in pairs(pages) do
                if dirty[record] and not (E.run and E.run.sent and E.run.sent.record == record) then
                    read_page(record, now)
                    break
                end
            end
            read_stock(now)
        end
        if E.run then run_roll(E.run, now) end
        if all_dirty then rebuild() end
    end

    function E.area_changed()
        if E.run then finish("warning", "Stopped: you left the area.") end
        E.scan, E.ready, E.items, E.events = nil, false, {}, {}
        pages, sources, dirty, chaos_used, blocked = {}, {}, {}, {}, {}
        E.stock, releasing, all_dirty = {}, false, true
    end

    return E
end
