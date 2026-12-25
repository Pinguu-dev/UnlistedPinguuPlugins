local Orbs = require("orbs")
local Walk = require("walk")

return function(Recipe, cfg)
    local E = { open = false, items = {}, stock = {}, need = {}, count = { roll = 0, done = 0, aside = 0, sort = 0 }, groups = {}, tabs = {}, moved = { done = 0, aside = 0 }, run = nil, scan = nil, ready = false, note = nil, events = {}, spent = {} }

    local OPEN_MS = 60000
    local OPEN_RETRY_MS = 4000
    local SCAN_MS = 20000
    local LOAD_RETRY_MS = 2500
    local SETTLE_MS = 700
    local REREAD_MS = 1500
    local ORB_WAIT_MS = 3000
    local GAP_MS = 150
    local MAX_DUDS = 2
    local TABS_MS = 2000
    local TAB_MS = 8000
    local MOVE_MS = 2000
    local MAX_TRIES = 3
    local BAG = "main"

    local releasing = false
    local dirty, read_at = {}, {}
    local pages, sources = {}, {}
    local sources_at = -math.huge
    local all_dirty = true
    local chaos_used, blocked, rolled = {}, {}, {}
    local tabs_at = -math.huge
    local strays, home, home_ids = {}, nil, {}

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
                local stored = storage and w.rarity ~= "normal" and not rolled[w.key]
                if not stored then groups[w.group] = (groups[w.group] or 0) + 1 end
                if not stored and (cfg[Recipe.group_key][w.group] or w.corrupted and rolled[w.key] or record == BAG) then
                    w.status, w.orb, w.why, w.miss = Recipe.judge(w, cfg, E.stock, chaos_used[w.key])
                    if blocked[w.key] then w.status, w.orb, w.why, w.miss = "aside", nil, blocked[w.key], nil end
                    if w.status == "roll" then Recipe.estimate(w, cfg, E.stock, need) end
                    if count[w.status] then count[w.status] += 1 end
                    if target_of(w, good, bad) then count.sort += 1 end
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
        elseif run and (run.sent or run.move or run.current and (E.find(run.current) or {}).record == BAG) then
            run.stopping = true
            if run.sent then run.text = "Finishing this orb" end
        elseif run then
            finish("info", "Stopped. " .. summary(run))
        end
    end

    local function new_run(total)
        E.note, E.spent = nil, {}
        E.run = { done = 0, aside = 0, total = total, duds = 0, next_at = 0, text = "Starting", current = nil, moved = 0, stayed = 0, skip = {}, no_room = {} }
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

    function E.start()
        if E.run or E.scan or not E.ready or not E.open or lost_tab() then return end
        if E.count.roll == 0 then return say("info", "Every " .. Recipe.one .. " already matches your goal.") end
        new_run(E.count.roll)
    end

    local function event(kind, w, orb, old)
        E.events[#E.events + 1] = { kind = kind, key = w.key, orb = orb, at = core.get_update_time(), from = old }
        if #E.events > 12 then table.remove(E.events, 1) end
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
            if w.key == sent.key and (w.base == sent.base or sent.orb.key == "vaal" and w.corrupted) then live = w end
        end
        if not live and sent.bag then live = find_stray(sent, now) end
        local moved = not live and sent.orb.key == "vaal"
        if live and live.readable and live.sig ~= sent.sig or moved and now - sent.at > ORB_WAIT_MS then
            run.sent, run.duds, run.refused = nil, 0, 0
            rolled[live and live.key or sent.key] = true
            if live then run.current = live.key end
            E.spent[sent.orb.key] = (E.spent[sent.orb.key] or 0) + 1
            if sent.orb.key == "chaos" then chaos_used[sent.key] = (chaos_used[sent.key] or 0) + 1 end
            run.next_at = now + GAP_MS
            sources_at = -math.huge
            event("orb", live or sent.item, sent.orb.key, sent.count)
            if moved then
                run.done += 1
                if targets() then
                    run.stayed += 1
                    run.stay_why = "a Vaal Orb changed the tier and I could not find them again"
                end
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

    local function go_home(w)
        return w.record == BAG and home and { item = w, back = true, tries = 0 } or nil
    end

    local function end_move(run, now, why)
        local w = run.move.item
        run.move = why and go_home(w) or nil
        run.next_at = now + GAP_MS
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
                if s.loaded and not pages[s.record] and Recipe.holds(s, home_ids) then pages[s.record], dirty[s.record] = {}, true end
            end
            dirty[BAG] = true
            run.move = nil
            return
        end
        if m.sent and now - m.sent < REREAD_MS then return end
        if m.tries >= MAX_TRIES or now - m.since > TAB_MS then
            run.move = nil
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

    local function run_move(run, now)
        local m = run.move
        if now < run.next_at then return end
        local cursor = call(core.cursor.get)
        if type(cursor) ~= "table" then return end
        if m.back then
            if cursor.empty then run_back(run, now) end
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
            if cursor.item and cursor.item.id ~= m.item.base then return finish("error", "Something else ended up on your cursor, so I stopped. " .. summary(run)) end
            if now - m.at > MOVE_MS then retry_move(run, now, "carry", m.tab.name .. " did not take it") end
        elseif m.step == "carry" then
            if cursor.empty then
                if now - m.at > MOVE_MS then retry_move(run, now, "find", "the game did not pick it up") end
            elseif cursor.item and cursor.item.id == m.item.base then
                put_down(run, now)
            else
                finish("error", "Something else ended up on your cursor, so I stopped. " .. summary(run))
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

    local function run_roll(run, now)
        if run.sent then return run_sent(run, now) end
        local w = run.current and E.find(run.current)
        if run.stopping and not (w and w.record == BAG) then return finish("info", "Stopped. " .. summary(run)) end
        if now < run.next_at then return end
        local held = call(core.cursor.get)
        if type(held) == "table" and held.empty == false then
            run.text = "Put down the item on your cursor"
            return
        end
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
            local tab = rolled[w.key] and target_of(w, targets())
            run.move = tab and { item = w, tab = tab, step = "find", tries = 0 } or go_home(w)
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
            if not w then return finish(run.stayed == 0 and "success" or "warning", "All done: " .. summary(run)) end
            run.current = w.key
        end
        local orb = Orbs.ORB[w.orb]
        local source = sources[w.orb]
        if not source then return finish("warning", "You are out of " .. orb.name .. ". " .. summary(run)) end
        local cap = cfg.caps[w.orb] or 0
        if cap > 0 and (E.spent[w.orb] or 0) >= cap then return finish("warning", "Your limit of " .. cap .. " " .. orb.name .. " is reached. " .. summary(run)) end
        local bag = nil
        if w.orb == "vaal" then
            local cell, full = call(core.inventory.find_space, 1, 1, BAG)
            if not cell and full == nil then return finish("warning", "Your inventory is full. A Vaal Orb can drop a waystone there, so make room first. " .. summary(run)) end
            local rows = bag_rows()
            if not rows then
                run.refused = (run.refused or 0) + 1
                run.next_at = now + 400
                if run.refused >= 5 then finish("error", "Your inventory could not be read. " .. summary(run)) end
                return
            end
            bag = {}
            for _, row in ipairs(rows) do bag[row.item_id] = true end
        end
        local r, why = call(core.inventory.apply, source.place, source.row, { stash_tab = w.record }, w.row, { queued = true })
        if r then
            run.sent = { key = w.key, record = w.record, base = w.base, sig = w.sig, orb = orb, at = now, ticket = r.ticket, item = w, count = #w.mods, bag = bag }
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
        if Recipe.sorts then read_tabs(now) end
        if E.scan then run_scan(E.scan, now) end
        if E.run and not E.open then 
            local held = E.run.move and E.run.move.step ~= "find"
            finish("warning", "The stash was closed. " .. summary(E.run) .. (held and " Check your cursor and inventory for one " .. Recipe.one .. "." or ""))
        end
        if E.ready and E.open and not E.scan then
            for record in pairs(pages) do
                if dirty[record] and not (E.run and E.run.sent and E.run.sent.record == record) then
                    read_page(record, now)
                    break
                end
            end
            read_stock(now)
        end
        local run = E.run
        if run then
            if run.move then run_move(run, now) elseif run.only_sort then run_sort(run, now) else run_roll(run, now) end
        end
        if all_dirty then rebuild() end
    end

    function E.area_changed()
        if E.run then finish("warning", "Stopped: you left the area.") end
        Walk.stop()
        E.scan, E.ready, E.items, E.events = nil, false, {}, {}
        pages, sources, dirty, chaos_used, blocked, rolled = {}, {}, {}, {}, {}, {}
        strays = {}
        E.stock, releasing, all_dirty = {}, false, true
    end

    return E
end
