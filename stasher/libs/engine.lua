local Rules = require("rules")
local Grid = require("sort.grid")
local Blocks = require("sort.blocks")
local Recipe = require("sort.recipe")
local Prices = require("prices")
local Groups = require("groups")
local Planner = require("sort.planner")
local Slice = require("sort.slice")
local Walk = require("walk")

local E = { open = false, tabs = {}, items = {}, plan = {}, groups = {}, missing = {}, job = nil, note = nil, preview = nil, undo = {} }

local BAG_W, BAG_H = 12, 5
local OPEN_MS = 60000
local OPEN_RETRY_MS = 4000
local TAB_MS = 8000
local SHOW_RETRY_MS = 700
local CONFIRM_MS = 1500
local CARRY_MS = 2000
local MAX_TRIES = 3
local MAX_REPLANS = 3
local SLICE_MS = 2.5
local PREVIEW_IDLE_MS = 1000
local PRICE_WAIT_MS = 4000
local PAGED = { map = true, breach = true, unique = true }
local RARITY = { normal = 0, magic = 1, rare = 2, unique = 3 }
local REASONS = {
    no_stash_nearby = "There is no stash nearby.",
    other_stash_open = "Close the guild stash first.",
    cursor_not_empty = "Your cursor holds an item. Put it down first.",
    trade_open = "Close the trade window first.",
}

local cfg = nil
local save_tabs = nil
local dirty = { items = true, plan = true }
local affinity = {}
local affinity_retry_at = 0
local tabs_at, items_at = -math.huge, -math.huge
local versions = {}
local wanted_at = -math.huge
local releasing = nil

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function rows_of(v)
    return type(v) == "table" and v or {}
end

local function reason(why)
    return REASONS[why] or "The game refused this: " .. tostring(why)
end

local function say(kind, text)
    E.note = { kind = kind, text = text, at = core.get_update_time() }
end

local function plural(n, word)
    return n .. " " .. word .. (n == 1 and "" or "s")
end

function E.setup(config, cached_tabs, on_tabs)
    cfg, save_tabs = config, on_tabs
    E.tabs = cached_tabs
end

function E.changed()
    dirty.plan = true
end

function E.inventory_changed()
    dirty.items = true
end

function E.stash_changed(record)
    versions[record] = (versions[record] or 0) + 1
end

function E.tabs_named(name)
    local out, want = {}, tostring(name):lower()
    for _, t in ipairs(E.tabs) do
        if not t.remove_only and t.name:lower() == want then out[#out + 1] = t end
    end
    return out
end

function E.recipe(record)
    return record and cfg.recipes["tab" .. record] or cfg.recipe
end

function E.sortable()
    local out = {}
    for _, t in ipairs(E.tabs) do
        if t.layout == "grid" and not t.remove_only then out[#out + 1] = t end
    end
    return out
end

local function tab_of(record)
    for _, t in ipairs(E.tabs) do
        if t.record == record then return t end
    end
    return nil
end

local function read_tabs(now)
    local bar, which = call(core.stash.get_tabs)
    if type(bar) ~= "table" or which == "guild" then return false end
    tabs_at = now
    local layouts = {}
    for _, s in ipairs(rows_of(call(core.stash.get_tab_state))) do layouts[s.record] = s.layout end
    local out, shown, changed = {}, nil, false
    for _, t in ipairs(bar) do
        if not t.is_folder and t.record and t.supported ~= false and t.name and t.name ~= "" then
            local tab = {
                record = t.record, name = tostring(t.name), type = tostring(t.type), layout = layouts[t.record] or "unknown",
                remove_only = t.remove_only == true, index = #out + 1,
            }
            local old = E.tabs[#out + 1]
            changed = changed or not old or old.name ~= tab.name or old.layout ~= tab.layout or old.record ~= tab.record
            out[#out + 1] = tab
            if t.selected then shown = tab end
        end
    end
    if #out == 0 then return false end
    changed = changed or #out ~= #E.tabs
    E.tabs, E.shown = out, shown
    if changed then
        save_tabs(out)
        dirty.plan = true
    end
    return true
end

local function each_cell(row, fn)
    for x = row.x, row.x + (row.w or 1) - 1 do
        for y = row.y, row.y + (row.h or 1) - 1 do
            if fn(x .. "," .. y) then return true end
        end
    end
    return false
end

function E.is_locked(row)
    return each_cell(row, function(key) return cfg.locked[key] == true end)
end

function E.toggle_lock(row)
    local value = nil
    if not E.is_locked(row) then value = true end
    each_cell(row, function(key) cfg.locked[key] = value end)
    dirty.plan = true
end

local function affinity_key(row)
    return tostring(row.id) .. "|" .. tostring(row.rarity)
end

local function read_affinity(row)
    local key = affinity_key(row)
    if affinity[key] == nil then
        local r, why = call(core.stash.resolve_deposit, row, { affinity = "only" })
        if type(r) == "table" then
            local records = {}
            for _, t in ipairs(r.targets or {}) do records[#records + 1] = t.record end
            affinity[key] = #records > 0 and records or false
        elseif why == "no_affinity" or why == "affinity_off" then
            affinity[key] = false
        end
    end
    return affinity[key]
end

local function decide(row)
    if E.is_locked(row) then return { row = row, stay = true, label = "Locked" } end
    if row.class == "QuestItem" then return { row = row, stay = true, label = "Quest item" } end
    local out = { row = row, names = {} }
    local group = Groups.find(row)
    local home = group and Groups.tab(group, E.tabs)
    local rule = not home and Rules.find(cfg.rules, row) or nil
    if home then
        out.names[1] = home.name
        out.by = "Your group " .. Groups.label(group)
    elseif rule then
        for _, n in ipairs(rule.tabs) do out.names[#out.names + 1] = n end
        out.by = Rules.category(rule.cat).label
    elseif cfg.affinity then
        local records = affinity[affinity_key(row)]
        out.affinity = records ~= false
        out.ask = records == nil
        if records then
            local tab = tab_of(records[1])
            out.label, out.by = tab and tab.name or "Affinity tab", "In-game affinity"
        end
    end
    if cfg.rest ~= "" then out.names[#out.names + 1] = cfg.rest end
    if not out.label then
        for _, n in ipairs(out.names) do
            local tab = E.tabs_named(n)[1]
            if tab then
                out.label = tab.name
                break
            end
        end
    end
    if not out.label and out.ask then out.label = "Affinity tab" end
    if not out.label then return { row = row, stay = true, label = rule and "Tab not found" or "No tab set", unset = not rule } end
    return out
end

local function make_plan()
    dirty.plan = false
    local plan, groups, by_label = {}, {}, {}
    local missing, by_need = {}, {}
    for _, row in ipairs(E.items) do
        local p = decide(row)
        plan[#plan + 1] = p
        local key = (p.stay and "stay " or "go ") .. p.label
        local g = by_label[key]
        if not g then
            g = { label = p.label, stay = p.stay, count = 0 }
            by_label[key] = g
            groups[#groups + 1] = g
        end
        g.count += 1
        if p.unset then
            local cat, text, label = Rules.category_of(row)
            local need = by_need[label]
            if not need then
                need = { cat = cat, text = text, label = label, count = 0 }
                by_need[label] = need
                missing[#missing + 1] = need
            end
            need.count += 1
        end
    end
    table.sort(missing, function(a, b) return a.label < b.label end)
    table.sort(groups, function(a, b)
        if (a.stay or false) ~= (b.stay or false) then return not a.stay end
        if a.count ~= b.count then return a.count > b.count end
        return a.label < b.label
    end)
    E.plan, E.groups, E.missing = plan, groups, missing
end

function E.to_stash()
    local n = 0
    for _, p in ipairs(E.plan) do
        if not p.stay then n += 1 end
    end
    return n
end

local function ask_affinity(now)
    if not cfg.affinity or now < affinity_retry_at then return end
    for _, p in ipairs(E.plan) do
        if p.ask and affinity[affinity_key(p.row)] == nil then
            read_affinity(p.row)
            if affinity[affinity_key(p.row)] == nil then
                affinity_retry_at = now + 1000
            else
                dirty.plan = true
            end
            return
        end
    end
end

local function read_items(now)
    local rows = call(core.inventory.get_items, "main")
    if type(rows) ~= "table" then return end
    dirty.items, items_at = false, now
    E.items = rows
    dirty.plan = true
end

local function cursor_item()
    local c = call(core.cursor.get)
    if type(c) ~= "table" then return nil, false end
    return c.item, c.empty == true
end

local function release_interact()
    releasing = nil
    for _, s in ipairs(rows_of(call(core.skill_book.get_skills))) do
        if tostring(s.id):find("Interact", 1, true) then call(core.combat.release_skill, s.skill_key or s.id, { queued = true }) end
    end
end

local function finish(kind, text)
    local job = E.job
    E.job = nil
    Walk.stop()
    if releasing then release_interact() end
    local parked = 0
    for _ in pairs(job.parked or {}) do parked += 1 end
    if job.kind == "sort" then
        local held = cursor_item()
        if held then
            local cell = call(core.inventory.find_space, held.w or 1, held.h or 1, "main")
            if cell then call(core.inventory.place, "main", cell.x, cell.y) end
        end
    end
    if parked > 0 then text ..= " " .. plural(parked, "item") .. " from the tab " .. (parked == 1 and "is" or "are") .. " still in your inventory." end
    if job.summary then text = job.summary .. " " .. text end
    if E.open and job.close and kind == "success" then
        call(core.game_ui.close_panels)
    elseif E.open and job.home then
        call(core.stash.show_tab, { record = job.home }, { queued = true })
    end
    dirty.items = true
    say(kind, text)
    core.log("Stasher: " .. text)
end

local function start(job)
    job.at, job.done, job.total, job.bad, job.next_at = core.get_update_time(), 0, 0, {}, 0
    job.phase = "open"
    job.text = "Opening the stash"
    E.job, E.note = job, nil
end

function E.stop()
    local job = E.job
    if not job then return end
    if job.phase == "moves" or job.phase == "return" or job.phase == "take" or job.phase == "give" then
        job.stopping = true
        job.text = "Stopping"
    else
        finish("info", job.kind == "stash" and "Stopped after " .. plural(job.done, "item") .. "." or "Stopped.")
    end
end

function E.start_stash()
    if E.job then return E.stop() end
    read_items(core.get_update_time())
    make_plan()
    if E.to_stash() == 0 then
        say("info", #E.items == 0 and "Your inventory is empty." or "Nothing to stash: every item is locked or has no tab.")
        return
    end
    start({ kind = "stash", close = cfg.close, touched = {}, failed = {} })
end

function E.start_sort()
    if E.job then return E.stop() end
    start({ kind = "sort", sorted = 0 })
end

function E.start_sort_all()
    if E.job then return E.stop() end
    start({ kind = "sort", sorted = 0, all = true, skipped = {} })
end

function E.start_gather()
    if E.job then return E.stop() end
    start({ kind = "gather", touched = {}, failed = {}, todo = {}, taken = {} })
end

function E.start_open()
    if E.job then return E.stop() end
    start({ kind = "open" })
end

function E.start_undo()
    if E.job then return E.stop() end
    start({ kind = "sort", sorted = 0, undo = true })
end

function E.can_undo()
    return E.shown ~= nil and E.undo[E.shown.record] ~= nil
end

local function run_open(job, now)
    if E.open then
        Walk.stop()
        if releasing then release_interact() end
        if select(2, cursor_item()) == false then return finish("error", REASONS.cursor_not_empty) end
        if read_tabs(now) and E.shown then
            job.home = E.shown.record
            job.phase = "begin"
        elseif now - job.at > OPEN_MS then
            finish("error", "The stash tabs could not be read.")
        end
        return
    end
    if now - job.at > OPEN_MS then
        return finish("error", job.refused and reason(job.refused) or "The stash did not open.")
    end
    local way = Walk.to_stash(now)
    if way == "blocked" then return finish("error", "I cannot reach your stash, something is in the way.") end
    job.text = way == "walking" and "Walking to your stash" or "Opening the stash"
    if way == "walking" then return end
    if job.asked and now - job.asked < (job.refused and 1000 or OPEN_RETRY_MS) then return end
    job.asked = now
    local ok, why = call(core.stash.open)
    job.refused = not ok and tostring(why) or nil
    if ok then releasing = true end
    if REASONS[job.refused] then finish("error", reason(job.refused)) end
end

local function tab_ready(job, tab, now)
    if job.bad[tab.record] then return nil end
    local s = call(core.stash.get_tab_state, { record = tab.record })
    if type(s) == "table" and s.shown and (s.loaded or tab.layout ~= "grid") then
        job.wait = nil
        return true
    end
    local w = job.wait
    if not w or w.record ~= tab.record then
        w = { record = tab.record, since = now, asked = -math.huge }
        job.wait = w
    end
    if now - w.since > TAB_MS then
        job.bad[tab.record], job.wait = true, nil
        return nil
    end
    if now - w.asked > SHOW_RETRY_MS then
        w.asked = now
        call(core.stash.show_tab, { record = tab.record }, { queued = true })
    end
    return false
end

local function has_room(row, tab)
    local cell, why = call(core.inventory.find_space, row.w or 1, row.h or 1, { stash_tab = tab.record })
    if cell then return true end
    if why ~= nil then return why ~= "not_loaded" and why ~= "loading" end
    if (row.max_stack or 1) > 1 then
        for _, it in ipairs(rows_of(call(core.stash.get_items, { record = tab.record }))) do
            if it.id == row.id and it.stack and it.max_stack and it.stack < it.max_stack then return true end
        end
    end
    return false
end

local function build_queue(job)
    make_plan()
    for _, p in ipairs(E.plan) do
        if not p.stay then
            local entry = { row = p.row, targets = {}, at = 1, tries = 0 }
            if p.affinity then entry.targets[1] = { affinity = true } end
            local seen = {}
            for _, name in ipairs(p.names) do
                for _, tab in ipairs(E.tabs_named(name)) do
                    if not seen[tab.record] then
                        seen[tab.record] = true
                        entry.targets[#entry.targets + 1] = { tab = tab }
                    end
                end
            end
            local first = entry.targets[1]
            if first then
                entry.order = first.affinity and -1 or first.tab.record == job.home and 0 or first.tab.index
                job.queue[#job.queue + 1] = entry
            end
        end
    end
    table.sort(job.queue, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        local ra, rb = a.row, b.row
        local sa, sb = (ra.w or 1) * (ra.h or 1), (rb.w or 1) * (rb.h or 1)
        if sa ~= sb then return sa > sb end
        if (ra.h or 1) ~= (rb.h or 1) then return (ra.h or 1) > (rb.h or 1) end
        if ra.class ~= rb.class then return tostring(ra.class) < tostring(rb.class) end
        if ra.name ~= rb.name then return tostring(ra.name) < tostring(rb.name) end
        return (ra.item_id or 0) < (rb.item_id or 0)
    end)
    job.total = #job.queue
end

local function next_target(entry, why)
    entry.at += 1
    entry.tries = 0
    entry.why = why or entry.why
end

local function touch(job, records)
    for _, record in ipairs(records) do
        local tab = tab_of(record)
        if tab and tab.layout == "grid" then job.touched[record] = true end
    end
end

local function stashed(job, records)
    job.done += 1
    touch(job, records)
    table.remove(job.queue, 1)
end

local function check_sent(job, now)
    local sent = job.sent
    local rows = call(core.inventory.get_item_rows, "main")
    if type(rows) ~= "table" then return false end
    local live = nil
    for _, r in ipairs(rows) do
        if r.item_id == sent.entry.row.item_id then live = r end
    end
    if not live then
        stashed(job, sent.records)
    elseif (live.stack or 1) < sent.stack then
        touch(job, sent.records)
        sent.entry.row = setmetatable({ stack = live.stack }, { __index = sent.entry.row })
        next_target(sent.entry, "the tab is full")
    elseif now - sent.at > CONFIRM_MS then
        sent.entry.tries += 1
        if sent.entry.tries >= 2 then next_target(sent.entry, "the tab did not take it") end
    else
        return false
    end
    job.sent = nil
    job.next_at = now + cfg.delay
    return now >= job.next_at
end

local function send(job, entry, opts, records, label, now)
    local r, why = call(core.stash.deposit, entry.source or entry.row, opts)
    if r then
        job.sent = { entry = entry, at = now, stack = entry.row.stack or 1, records = records }
        job.text = tostring(entry.row.unique_name or entry.row.name) .. " to " .. label
        return
    end
    if why == "no_item" then return stashed(job, records) end
    if why == "cursor_not_empty" or why == "trade_open" then return finish("error", reason(why)) end
    next_target(entry, tostring(why))
end

local function finish_stash(job)
    if #job.failed == 0 then
        job.summary = job.kind == "gather" and (job.done == 0 and "Every group was in its tab already." or plural(job.done, "item") .. " collected.") or plural(job.done, "item") .. " stashed."
    else
        local f = job.failed[1]
        job.summary = plural(job.done, "item") .. (job.kind == "gather" and " collected, " or " stashed, ") .. #job.failed .. (job.kind == "gather" and " not put away: " or " left: ") .. tostring(f.row.unique_name or f.row.name) .. " (" .. tostring(f.why or "no tab has room") .. ")" .. (#job.failed > 1 and " and more." or ".")
    end
    if job.stopping then return finish("info", "Stopped after " .. plural(job.done, "item") .. ".") end
    if job.kind == "gather" then
        for _, g in ipairs(Groups.list) do
            local tab = Groups.tab(g, E.tabs)
            if tab and tab.layout == "grid" then job.touched[tab.record] = true end
        end
    end
    local records = {}
    if cfg.tidy or job.kind == "gather" then
        for _, t in ipairs(E.tabs) do
            if job.touched[t.record] then records[#records + 1] = t.record end
        end
    end
    if #records == 0 then
        local text = job.summary
        job.summary = nil
        return finish(#job.failed == 0 and "success" or "warning", text)
    end
    E.job = {
        kind = "sort", phase = "next", records = records, sorted = 0, summary = job.summary, close = job.close and #job.failed == 0,
        home = job.home, at = job.at, done = 0, total = 0, bad = {}, next_at = 0, text = "Tidying up",
    }
end

local function run_stash(job, now)
    if not job.queue then
        job.queue = {}
        build_queue(job)
        job.text = "Stashing"
    end
    if job.sent and not check_sent(job, now) then return end
    if now < job.next_at then return end
    local entry = job.queue[1]
    if not entry then
        if job.kind ~= "gather" then return finish_stash(job) end
        job.phase = "take"
        return
    end
    local target = entry.targets[entry.at]
    if not target then
        job.failed[#job.failed + 1] = entry
        table.remove(job.queue, 1)
        return
    end
    entry.source = entry.source or entry.row
    if target.affinity then
        local records = read_affinity(entry.source)
        if records == false then return next_target(entry) end
        local tab = records and tab_of(records[1])
        return send(job, entry, { affinity = "only" }, records or {}, tab and tab.name or "its affinity tab", now)
    end
    local tab = target.tab
    if tab.layout ~= "grid" then
        for _, record in ipairs(read_affinity(entry.source) or {}) do
            if record == tab.record then return send(job, entry, { affinity = "only" }, {}, tab.name, now) end
        end
    end
    local ready = tab_ready(job, tab, now)
    if ready == nil then return next_target(entry, tab.name .. " did not open") end
    if not ready then
        job.text = "Opening " .. tab.name
        return
    end
    if tab.layout == "grid" and not has_room(entry.row, tab) then return next_target(entry, tab.name .. " is full") end
    local opts = PAGED[tab.layout] and { affinity = false } or { tab = { record = tab.record } }
    send(job, entry, opts, { tab.record }, tab.name, now)
end

local function read_grid(tab)
    local rows = call(core.stash.get_items, { record = tab.record })
    if type(rows) ~= "table" then return nil end
    local size = tab.type:find("quad", 1, true) and 24 or 12
    local with_value = Recipe.needs_value(E.recipe(tab.record))
    local items, fixed, by_id = {}, {}, {}
    for i, r in ipairs(rows) do
        local w, h = r.w or 1, r.h or 1
        if r.x + w > 12 or r.y + h > 12 then size = 24 end
        local item = {
            id = i, base = r.id, x = r.x, y = r.y, w = w, h = h, className = tostring(r.class_name or r.class),
            rarity = RARITY[r.rarity] or 0, ilvl = r.ilvl or 0, name = tostring(r.unique_name or r.name), row = r,
            baseName = tostring(r.name), need = r.required_level or 0, quality = r.quality or 0, stack = r.stack or 1,
            divine = with_value and Prices.divine(r) or 0,
        }
        by_id[i] = item
        if r.locked_in_place then fixed[#fixed + 1] = item else items[#items + 1] = item end
    end
    return { record = tab.record, name = tab.name, size = size, items = items, fixed = fixed, by_id = by_id }
end

local function pack(grid)
    local infos, zones = {}, {}
    for i, g in ipairs(Groups.list) do
        local tab = Groups.tab(g, E.tabs)
        local rect = g.rect and tab and tab.record == grid.record and g.rect or nil
        if rect and (rect.x + rect.w > grid.size or rect.y + rect.h > grid.size) then rect = nil end
        infos[i] = { uid = g.uid, label = Groups.label(g), place = i, rect = rect }
        if rect then zones[#zones + 1] = rect end
    end
    return Blocks.pack(grid.size, grid.items, grid.fixed, E.recipe(grid.record), function(it)
        local _, i = Groups.find(it.row)
        return i and infos[i]
    end, zones)
end

local function restore(grid)
    local saved, placements, moved = E.undo[grid.record], {}, 0
    for _, item in ipairs(grid.items) do
        local old = saved and saved.places[item.x .. "," .. item.y]
        if not old or old.base ~= item.base then
            E.undo[grid.record] = nil
            return { ok = false, message = "The tab changed since then, so I cannot put it back." }
        end
        placements[item.id] = { x = old.x, y = old.y }
        if old.x ~= item.x or old.y ~= item.y then moved += 1 end
    end
    return { ok = true, placements = placements, moved = moved }
end

local function remember(job)
    if job.replans > 0 then
        E.undo[job.tab.record] = nil
        return
    end
    local places = {}
    for _, item in ipairs(job.grid.items) do
        local to = job.placements[item.id]
        places[to.x .. "," .. to.y] = { base = item.base, x = item.x, y = item.y }
    end
    E.undo[job.tab.record] = { places = places }
end

local function skip(job, text)
    if not job.all then return finish("error", text) end
    job.skipped[#job.skipped + 1] = job.tab.name
    job.phase = "next"
end

local function bag_obstacles()
    local out = {}
    for _, r in ipairs(E.items) do out[#out + 1] = { x = r.x, y = r.y, w = r.w or 1, h = r.h or 1 } end
    for key in pairs(cfg.locked) do
        local x, y = key:match("^(%d+),(%d+)$")
        out[#out + 1] = { x = tonumber(x), y = tonumber(y), w = 1, h = 1 }
    end
    return out
end

local function next_tab(job)
    local record = table.remove(job.records, 1)
    if not record then
        local text = job.undo and "The old order is back." or job.sorted == 0 and "Everything is in order already." or "Tidied up with " .. plural(job.sorted, "move") .. "."
        if job.skipped and #job.skipped > 0 then return finish("warning", text .. " Skipped: " .. table.concat(job.skipped, ", ") .. ".") end
        return finish("success", text)
    end
    job.tab = tab_of(record)
    job.replans, job.parked, job.priced = 0, {}, nil
    job.phase = "show"
end

local function run_plan(job, now)
    if not job.co then
        if dirty.items then return end
        local grid = read_grid(job.tab)
        if not grid then return end
        if not job.undo and Recipe.needs_value(E.recipe(job.tab.record)) and Prices.waiting > 0 then
            job.priced = job.priced or now
            job.text = "Looking up prices"
            if now - job.priced < PRICE_WAIT_MS then return end
        end
        local bag = bag_obstacles()
        job.grid = grid
        job.text = "Planning " .. job.tab.name
        job.co = coroutine.create(function()
            local r = job.undo and restore(grid) or pack(grid)
            if not r.ok or r.moved == 0 then return { pack = r } end
            return {
                pack = r,
                route = Planner.plan({
                    stashW = grid.size, stashH = grid.size, movableItems = grid.items, lockedStashItems = grid.fixed,
                    targetPositions = r.placements, bufferW = BAG_W, bufferH = BAG_H, bufferObstacles = bag,
                }),
            }
        end)
    end
    local done, r, err = Slice.resume(job.co, SLICE_MS)
    if not done then return end
    job.co = nil
    if not r then
        core.log_error("Stasher: planning failed: " .. tostring(err))
        return finish("error", "Planning this tab failed. The log has the details.")
    end
    if not r.pack.ok then return skip(job, r.pack.message) end
    if not r.route then
        job.phase = "next"
        return
    end
    if not r.route.ok then return skip(job, r.route.message) end
    job.placements = r.pack.placements
    job.moves, job.move, job.step, job.tries = r.route.moves, 1, "lift", 0
    job.done, job.total = 0, #r.route.moves
    job.phase = "moves"
    job.text = "Sorting " .. job.tab.name
end

local function container(job, name)
    return name == "stash" and { stash_tab = job.tab.record } or "main"
end

local function rows_in(job, name)
    if name == "stash" then return call(core.stash.get_item_rows, { record = job.tab.record }) end
    return call(core.inventory.get_item_rows, "main")
end

local function row_at(rows, x, y, base)
    for _, r in ipairs(rows_of(rows)) do
        if r.x == x and r.y == y and r.id == base then return r end
    end
    return nil
end

local function parked_spots(job)
    local out = {}
    for key, spot in pairs(job.parked) do
        spot.key = key
        out[#out + 1] = spot
    end
    table.sort(out, function(a, b)
        if a.w * a.h ~= b.w * b.h then return a.w * a.h > b.w * b.h end
        return a.key < b.key
    end)
    return out
end

local function put_back(job, after)
    job.phase, job.after, job.sent = "return", after, nil
end

local function run_return(job, now)
    if select(2, cursor_item()) == false then
        return finish("warning", "Sorting stopped with an item on your cursor.")
    end
    if job.sent and now - job.sent.at > CONFIRM_MS then return finish("warning", "Sorting stopped.") end
    local spot = parked_spots(job)[1]
    if not spot then
        if job.after == "replan" and not job.stopping then
            job.phase = "show"
            dirty.items = true
            return
        end
        if job.gave_up then return finish("warning", "The tab kept changing, sorting stopped.") end
        return finish("info", "Stopped.")
    end
    local rows = call(core.inventory.get_item_rows, "main")
    if type(rows) ~= "table" then return end
    local row = row_at(rows, spot.x, spot.y, spot.base)
    if not row then
        job.parked[spot.key], job.sent = nil, nil
    elseif not job.sent then
        job.sent = { at = now }
        local ready = tab_ready(job, job.tab, now)
        if ready then
            call(core.stash.deposit, row, { tab = { record = job.tab.record } })
        else
            job.sent = nil
            if ready == nil then finish("warning", "Sorting stopped.") end
        end
    end
end

local function parked_fit(job)
    local spots = parked_spots(job)
    if #spots == 0 then return true end
    local rows = rows_in(job, "stash")
    if type(rows) ~= "table" then return false end
    local grid = Grid.new(job.grid.size, job.grid.size)
    for _, r in ipairs(rows) do grid:lockRect(r.x, r.y, r.w or 1, r.h or 1) end
    for _, spot in ipairs(spots) do
        local x, y = grid:findFreeSlot(spot.w, spot.h)
        if not x then return false end
        grid:lockRect(x, y, spot.w, spot.h)
    end
    return true
end

local function interrupted(job)
    job.replans += 1
    if job.replans > MAX_REPLANS then job.stopping, job.gave_up = true, true end
    put_back(job, "replan")
end

local function run_moves(job, now)
    if now < job.next_at then return end
    local m = job.moves[job.move]
    if not m then
        remember(job)
        job.phase = "next"
        return
    end
    local held, empty = cursor_item()
    if job.step == "lift" then
        if job.stopping and parked_fit(job) then return put_back(job, "stop") end
        if not empty then
            job.held_at = job.held_at or now
            if now - job.held_at > CARRY_MS then finish("error", REASONS.cursor_not_empty) end
            return
        end
        job.held_at = nil
        local item = job.grid.by_id[m.itemId]
        local row = row_at(rows_in(job, m.fromContainer), m.fromX, m.fromY, item.base)
        if not row then
            job.missing_at = job.missing_at or now
            if now - job.missing_at > CONFIRM_MS then
                job.missing_at = nil
                interrupted(job)
            end
            return
        end
        job.missing_at = nil
        job.item = item
        local r, why = call(core.inventory.lift, container(job, m.fromContainer), row)
        if r then
            job.step, job.step_at = "carry", now
        else
            job.tries += 1
            job.next_at = now + 300
            if job.tries >= MAX_TRIES then
                core.log_warning("Stasher: lift refused: " .. tostring(why))
                interrupted(job)
            end
        end
    elseif job.step == "carry" then
        if not held then
            if now - job.step_at > CARRY_MS then
                job.step = "lift"
                job.tries += 1
                if job.tries >= MAX_TRIES then interrupted(job) end
            end
            return
        end
        if m.fromContainer == "buffer" then job.parked[m.fromX .. "," .. m.fromY] = nil end
        local r, why = call(core.inventory.place, container(job, m.toContainer), m.toX, m.toY)
        if r then
            job.step, job.step_at = "drop", now
        elseif now - job.step_at > CARRY_MS then
            finish("error", reason(why))
        end
    elseif empty then
        if m.toContainer == "buffer" then job.parked[m.toX .. "," .. m.toY] = { x = m.toX, y = m.toY, w = m.w, h = m.h, base = job.item.base } end
        job.move += 1
        job.done += 1
        job.sorted += 1
        job.step, job.tries = "lift", 0
        job.next_at = now + cfg.delay
    elseif held and held.id ~= job.item.base then
        finish("warning", "Something else ended up on your cursor, sorting stopped.")
    elseif now - job.step_at > CARRY_MS then
        job.step, job.step_at = "carry", now
        job.tries += 1
        if job.tries >= MAX_TRIES then finish("error", "The game did not take an item back, sorting stopped.") end
    end
end

local function scan(job, now)
    local tab = job.scan[1]
    if not tab then
        job.total = #job.todo
        job.phase = "take"
        return
    end
    job.text = "Looking through " .. tab.name
    local ready = tab_ready(job, tab, now)
    if ready == false then return end
    if ready then
        local rows = call(core.stash.get_items, { record = tab.record })
        if type(rows) ~= "table" then return end
        for _, r in ipairs(rows) do
            local group = not r.locked_in_place and Groups.find(r)
            local home = group and Groups.tab(group, E.tabs)
            if home and home.record ~= tab.record then job.todo[#job.todo + 1] = { row = r, from = tab, to = home } end
        end
    end
    table.remove(job.scan, 1)
end

local function give(job)
    job.phase, job.queue, job.sent = "give", {}, nil
    for _, row in ipairs(rows_of(call(core.inventory.get_items, "main"))) do
        local to = job.taken[row.id]
        if to and (not job.before[row.item_id] or not E.is_locked(row)) then
            job.queue[#job.queue + 1] = { row = row, targets = { { tab = to } }, at = 1, tries = 0 }
        end
    end
    job.taken = {}
end

local function take(job, now)
    local t = job.todo[1]
    if job.stopping or #job.failed > 0 then job.todo, t = {}, nil end
    if job.pull then
        local rows = call(core.stash.get_item_rows, { record = job.pull.record })
        if type(rows) ~= "table" then return end
        if not row_at(rows, job.pull.x, job.pull.y, job.pull.id) then
            job.taken[job.pull.id] = job.pull.to
            job.pull = nil
            table.remove(job.todo, 1)
            job.next_at = now + cfg.delay
        elseif now - job.pull.at > CONFIRM_MS then
            job.failed[#job.failed + 1] = { row = job.pull.row, why = "the game did not hand it over" }
            job.pull = nil
        end
        return
    end
    if now < job.next_at then return end
    if not t then
        if next(job.taken) then return give(job) end
        return finish_stash(job)
    end
    if not call(core.inventory.find_space, t.row.w or 1, t.row.h or 1, "main") then
        if next(job.taken) then return give(job) end
        return finish("warning", "Your inventory is full, so I cannot carry anything.")
    end
    job.text = "Collecting from " .. t.from.name
    local ready = tab_ready(job, t.from, now)
    if ready == false then return end
    if ready == nil then
        table.remove(job.todo, 1)
        return
    end
    local r, why = call(core.stash.withdraw, t.row, { tab = { record = t.from.record } })
    if r then
        job.pull = { at = now, row = t.row, x = t.row.x, y = t.row.y, id = t.row.id, to = t.to, record = t.from.record }
    elseif why == "no_item" then
        table.remove(job.todo, 1)
    else
        job.failed[#job.failed + 1] = { row = t.row, why = tostring(why) }
    end
end

local function run_gather(job, now)
    if job.phase == "begin" then
        job.before, job.scan = {}, E.sortable()
        for _, row in ipairs(rows_of(call(core.inventory.get_item_rows, "main"))) do job.before[row.item_id] = true end
        job.phase = "scan"
    elseif job.phase == "scan" then
        scan(job, now)
    elseif job.phase == "take" then
        take(job, now)
    else
        run_stash(job, now)
    end
end

local function run_sort(job, now)
    if job.phase == "begin" and job.all then
        job.records = {}
        for _, t in ipairs(E.sortable()) do job.records[#job.records + 1] = t.record end
        job.phase = "next"
    elseif job.phase == "begin" then
        if E.shown.layout ~= "grid" or E.shown.remove_only then
            return finish("info", E.shown.name .. " keeps its own order. Open a normal, premium or quad tab.")
        end
        job.records = { E.shown.record }
        job.phase = "next"
    end
    if job.phase == "next" then next_tab(job) end
    if E.job ~= job then return end
    if job.phase == "show" then
        local ready = tab_ready(job, job.tab, now)
        if ready == nil then return skip(job, job.tab.name .. " did not open.") end
        if ready then
            job.phase = "plan"
            dirty.items = true
        end
    elseif job.phase == "plan" then
        run_plan(job, now)
    elseif job.phase == "moves" then
        run_moves(job, now)
    elseif job.phase == "return" then
        run_return(job, now)
    end
end

function E.want_preview()
    wanted_at = core.get_update_time()
end

local function run_preview(now)
    local tab = E.shown
    if now - wanted_at > PREVIEW_IDLE_MS or not tab or tab.layout ~= "grid" then return end
    local recipe = E.recipe(tab.record)
    local key = table.concat({ tab.record, versions[tab.record] or 0, Recipe.sign(recipe), Groups.sign(), Recipe.needs_value(recipe) and Prices.waiting == 0 and Prices.rev or 0 }, "|")
    local p = E.coming or E.preview
    if not p or p.key ~= key then
        local s = call(core.stash.get_tab_state, { record = tab.record })
        if type(s) ~= "table" or not s.loaded then return end
        local grid = read_grid(tab)
        if not grid then return end
        E.coming = { key = key, grid = grid, co = coroutine.create(function() return pack(grid) end) }
        return
    end
    if not p.co then return end
    local done, r, err = Slice.resume(p.co, SLICE_MS)
    if done then
        p.co, p.result = nil, r
        E.preview, E.coming = p, nil
        if err then core.log_error("Stasher: preview failed: " .. err) end
    end
end

function E.find(text)
    local out = {}
    if text == "" then return out end
    local rows = rows_of(call(core.stash.get_loaded_items, { light = true }))
    for _, r in ipairs(rows) do
        if E.matches(r, text) then out[r.record] = (out[r.record] or 0) + 1 end
    end
    return out
end

function E.matches(row, text)
    local name = (tostring(row.name) .. " " .. tostring(row.unique_name or "") .. " " .. tostring(row.class_name or row.class) .. " " .. tostring(row.rarity or "")):lower()
    for word in text:lower():gmatch("%S+") do
        if not name:find(word, 1, true) then return false end
    end
    return true
end

function E.tick(now)
    Prices.tick(now)
    local open = call(core.game_ui.is_open, "stash") == true
    if open ~= E.open then
        E.open = open
        tabs_at = -math.huge
        if open then affinity = {} else E.shown, E.preview, E.coming = nil, nil, nil end
        dirty.plan = true
    end
    if open and now - tabs_at > 500 then read_tabs(now) end
    if dirty.items or now - items_at > 5000 then read_items(now) end

    local job = E.job
    if job then
        if job.phase == "open" then
            run_open(job, now)
            if E.job == job and job.kind == "open" and job.phase == "begin" then E.job = nil end
        elseif not open then
            finish("warning", "The stash was closed.")
        elseif job.kind == "stash" then
            run_stash(job, now)
        elseif job.kind == "gather" then
            run_gather(job, now)
        else
            run_sort(job, now)
        end
    elseif open then
        ask_affinity(now)
        run_preview(now)
    end
    if dirty.plan and not E.job then make_plan() end
end

function E.area_changed()
    Walk.stop()
    if E.job then
        E.job.parked = nil
        E.job = nil
        say("warning", "Stopped: you left the area.")
    end
    E.open, E.shown, E.preview, E.coming, releasing = false, nil, nil, nil, nil
    affinity, E.undo = {}, {}
    dirty.items = true
end

return E
