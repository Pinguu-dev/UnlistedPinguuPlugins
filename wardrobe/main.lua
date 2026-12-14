local kit = core.ui.kit

local ICONS = {}
for _, name in ipairs(core.ui.icons() or {}) do ICONS[name] = true end

local function ic(...)
    for _, name in ipairs({ ... }) do
        if ICONS[name] then return name end
    end
    return nil
end

local RECHECK_MS = 2000
local RETRY_MS = 1500
local SHOWS = { "All", "Model", "Effect" }

local store = core.storage.get("wardrobe")
if type(store) ~= "table" then store = {} end
store.look = type(store.look) == "table" and store.look or {}
store.outfits = type(store.outfits) == "table" and store.outfits or {}
if store.auto == nil then store.auto = true end
for key, item in pairs(store.look) do
    if item.mode == "skill" or item.slot_name == "Skill Gem Effect" then store.look[key] = nil end
end
for _, o in ipairs(store.outfits) do
    for key, item in pairs(o.look or {}) do
        if item.mode == "skill" or item.slot_name == "Skill Gem Effect" then o.look[key] = nil end
    end
end

local function save()
    core.storage.set("wardrobe", store)
end

local MAX_REAPPLY = 3

local state = {
    failed = {},
    reapplied = {},
    halted = nil,
    queue = {},
    job = nil,
    last = nil,
    error = nil,
    next_check = 0,
    wait_until = 0,
    wearing = 0,
}

local cat = { loaded = false, entries = {}, categories = { "All categories" }, error = nil }
local view = { text = "", category = 1, shows = 1, shown = {}, pick = nil, dirty = true, outfit_name = "" }

local function load_catalog()
    if cat.loaded then return end
    local list, why = core.mtx.catalog()
    if not list then
        cat.error = tostring(why)
        return
    end
    local entries, cats, seen = {}, {}, {}
    for _, c in ipairs(list) do
        local variants = c.variants or {}
        if #variants > 1 then
            for _, v in ipairs(variants) do
                entries[#entries + 1] = {
                    name = c.name .. " (" .. tostring(v.label) .. ")",
                    type_key = v.type_key,
                    type = c.type,
                    category = c.category,
                    theme = c.theme,
                    description = c.description,
                    icon = v.icon or c.icon,
                    shows = v.shows or c.shows,
                    slots = v.slots or c.slots,
                }
            end
        else
            entries[#entries + 1] = {
                name = c.name,
                type_key = c.type_key,
                type = c.type,
                category = c.category,
                theme = c.theme,
                description = c.description,
                icon = c.icon,
                shows = c.shows,
                slots = c.slots,
            }
        end
        if c.category and not seen[c.category] and (#(c.slots or {}) > 0 or c.shows == "model" or c.shows == "effect") then
            seen[c.category] = true
            cats[#cats + 1] = c.category
        end
    end
    table.sort(cats)
    local categories = { "All categories" }
    for _, name in ipairs(cats) do categories[#categories + 1] = name end
    cat.entries = entries
    cat.categories = categories
    cat.loaded = true
    cat.error = nil
    view.dirty = true
end

local function refilter()
    if not view.dirty then return end
    view.dirty = false
    local text = view.text:lower()
    local wanted_cat = view.category > 1 and cat.categories[view.category] or nil
    local wanted_shows = view.shows == 2 and "model" or (view.shows == 3 and "effect" or nil)
    local out = {}
    for _, e in ipairs(cat.entries) do
        local ok = #(e.slots or {}) > 0 or e.shows == "model" or e.shows == "effect"
        if wanted_cat and e.category ~= wanted_cat then ok = false end
        if ok and wanted_shows and e.shows ~= wanted_shows then ok = false end
        if ok and text ~= "" then
            local hay = (e.name .. " " .. tostring(e.type) .. " " .. tostring(e.theme)):lower()
            if not hay:find(text, 1, true) then ok = false end
        end
        if ok then out[#out + 1] = e end
    end
    view.shown = out
    view.pick = nil
end

local function look_key(slot)
    return "s" .. tostring(slot)
end

local function queued(type_key)
    if state.job and state.job.key == type_key then return true end
    for _, j in ipairs(state.queue) do
        if j.key == type_key then return true end
    end
    return false
end

local function enqueue(type_key, name, slot)
    if queued(type_key) or state.halted then return end
    state.queue[#state.queue + 1] = { key = type_key, name = name, slot = slot }
end

local function take_off(slot)
    for i = #state.queue, 1, -1 do
        if state.queue[i].slot == slot then table.remove(state.queue, i) end
    end
    store.look[look_key(slot)] = nil
    save()
    local r, why = core.mtx.preview_clear(slot)
    if not r then state.error = "Take off failed: " .. tostring(why) end
end

local function take_off_all()
    state.queue = {}
    state.job = nil
    store.look = {}
    save()
    local r, why = core.mtx.preview_clear()
    if not r then state.error = "Take off failed: " .. tostring(why) end
end

local function run_job(now)
    if state.halted then return end
    if now < state.wait_until then return end
    if not state.job then state.job = table.remove(state.queue, 1) end
    local job = state.job
    if not job then return end
    local r, why = core.mtx.preview(job.slot, job.key)
    if r and r.mode == "skill" then
        core.mtx.preview_clear(r.slot)
        state.failed[job.key] = "skill effects are turned off"
        state.error = tostring(r.name or job.name) .. ": skill gem effect previews are turned off (they crashed the client)"
        state.job = nil
        return
    end
    if r then
        store.look[look_key(r.slot)] = { type_key = r.type_key, name = r.name or job.name, slot_name = r.slot_name, mode = r.mode }
        save()
        state.last = (r.name or job.name or "?") .. " on " .. tostring(r.slot_name or r.slot) .. (r.mode == "ui_only" and " (icon only)" or "")
        state.error = nil
        state.job = nil
        return
    end
    if why == "pending" then return end
    if why == "busy" or why == "backoff" or why == "timeout" or why == "not_in_game" then
        state.wait_until = now + RETRY_MS
        return
    end
    state.error = tostring(job.name or job.key) .. ": " .. tostring(why)
    state.failed[job.key] = tostring(why)
    state.job = nil
    if tostring(why):find("disabled", 1, true) or tostring(why):find("fault", 1, true) then
        state.halted = tostring(why)
        state.queue = {}
        core.log_warning("Wardrobe: previews stopped: " .. tostring(why))
    end
end

local function reapply()
    local list = core.mtx.previews() or {}
    local active = {}
    local count = 0
    for _, p in ipairs(list) do
        if p.active then
            active[look_key(p.slot)] = p.type_key
            count = count + 1
        end
    end
    state.wearing = count
    if not store.auto or state.halted then return end
    for key, item in pairs(store.look) do
        if active[key] ~= item.type_key and not state.failed[item.type_key] then
            local n = state.reapplied[item.type_key] or 0
            if n < MAX_REAPPLY then
                state.reapplied[item.type_key] = n + 1
                enqueue(item.type_key, item.name, tonumber(key:sub(2)))
            end
        end
    end
end

local function apply_outfit(outfit)
    take_off_all()
    for key, item in pairs(outfit.look or {}) do
        store.look[key] = { type_key = item.type_key, name = item.name, slot_name = item.slot_name }
        enqueue(item.type_key, item.name, tonumber(key:sub(2)))
    end
    save()
end

local function copy_look()
    local out = {}
    for key, item in pairs(store.look) do
        out[key] = { type_key = item.type_key, name = item.name, slot_name = item.slot_name }
    end
    return out
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    local now = core.get_update_time()
    if now >= state.next_check then
        state.next_check = now + RECHECK_MS
        reapply()
    end
    run_job(now)
end

function on_area_change(area)
    state.reapplied = {}
    state.next_check = 0
    state.wait_until = 0
end

local function look_rows()
    local rows = {}
    for key, item in pairs(store.look) do
        rows[#rows + 1] = { key = key, slot = tonumber(key:sub(2)), item = item }
    end
    table.sort(rows, function(a, b) return (a.slot or 0) < (b.slot or 0) end)
    return rows
end

local function draw_catalog()
    if not cat.loaded then
        load_catalog()
        if not cat.loaded then
            kit.callout("error", "The cosmetics catalog could not be read: " .. tostring(cat.error))
            return
        end
    end
    local changed, text = kit.input("search", view.text, { hint = "Search name, type or theme" })
    if changed then
        view.text = text
        view.dirty = true
    end
    local cc, ci = kit.dropdown("category", cat.categories, view.category, { width = 240, search = true })
    if cc then
        view.category = ci
        view.dirty = true
    end
    kit.same_line()
    local sc, si = kit.segmented("shows", SHOWS, view.shows)
    if sc then
        view.shows = si
        view.dirty = true
    end
    refilter()
    local shown = view.shown
    if #shown == 0 then
        kit.empty(ic("search-x", "info") or "info", "Nothing found", "Try another search or category")
        return
    end
    local clicked = kit.list("catalog", #shown, function(i)
        local e = shown[i]
        return { title = e.name, detail = e.type or e.category or "", image = e.icon, dot = queued(e.type_key) and { 245, 184, 61, 255 } or nil }
    end, { selected = view.pick, fill = true })
    if clicked then view.pick = clicked end
end

local checks = {}

local function check_of(e)
    local c = checks[e.type_key]
    local now = core.get_update_time()
    if c and now - c.at < 3000 then return c end
    local r, why = core.mtx.preview_check(e.type_key)
    c = { at = now, ok = r ~= nil, mode = r and r.mode, reason = r and r.ui_only_reason or why }
    checks[e.type_key] = c
    return c
end

local function explain(reason)
    reason = tostring(reason)
    if reason:find("no_visual_slot", 1, true) then return "Wear the matching item first (" .. (reason:match(":%s*(.+)$") or "item") .. ")" end
    if reason == "no_inworld_visual" then return "Only the item icon changes: this cosmetic has no look on the character" end
    if reason == "slot_not_allowed" or reason == "unknown_mtx" or reason == "no_data" then return "This kind of cosmetic cannot be tried on (e.g. skill gem effects)" end
    if reason:find("inworld_preview_disabled", 1, true) then return "Turn on the in-world preview in Unlisted Settings -> Privacy" end
    return reason
end

local function draw_selected()
    local e = view.pick and view.shown[view.pick]
    if not e then
        kit.text("Click a cosmetic in the catalog to see it here.", { muted = true })
        return
    end
    kit.columns({ 1, 3 }, function(col)
        if col == 1 then
            kit.image(e.icon or "", { size = 72 })
        else
            kit.text(e.name, {})
            kit.text(table.concat({ tostring(e.type or "?"), tostring(e.theme or "-"), tostring(e.shows or "?") }, "  |  "), { muted = true })
            if e.description and e.description ~= "" then kit.text(e.description, { muted = true }) end
            local slots = {}
            for _, sl in ipairs(e.slots or {}) do slots[#slots + 1] = tostring(sl.name or sl.slot) end
            if #slots > 0 then kit.text("Slot: " .. table.concat(slots, ", "), { muted = true }) end
            local c = check_of(e)
            if not c.ok then
                kit.callout("warning", explain(c.reason), { title = "Cannot try this on" })
                return
            end
            if c.mode == "skill" then
                kit.callout("warning", "Skill gem effect previews crashed the game client once, so they are turned off.", { title = "Cannot try this on" })
                return
            end
            if c.mode == "ui_only" then kit.text(explain(c.reason), { muted = true }) end
            if kit.button("Try on", { kind = "primary", icon = ic("shirt", "user", "sparkles") }) then
                enqueue(e.type_key, e.name, nil)
            end
        end
    end)
end

local function draw_look()
    local rows = look_rows()
    if #rows == 0 then
        kit.empty(ic("shirt", "info") or "info", "Nothing tried on", "Pick a cosmetic in the catalog and press Try on")
    end
    for _, row in ipairs(rows) do
        kit.field(tostring(row.item.slot_name or ("Slot " .. tostring(row.slot))), function()
            kit.text(tostring(row.item.name or row.item.type_key), {})
            kit.same_line()
            if kit.button("", { kind = "ghost", icon = ic("x") }) then take_off(row.slot) end
        end, { wide = true })
    end
    if #rows > 0 and kit.button("Take everything off", { kind = "danger", icon = ic("rotate-ccw", "undo", "x") }) then take_off_all() end
    local ac, av = kit.toggle("Keep the look on (re-apply after area changes and server updates)", store.auto)
    if ac then
        store.auto = av
        save()
    end
end

local function draw_outfits()
    local changed, name = kit.input("outfit_name", view.outfit_name, { hint = "Outfit name" })
    if changed then view.outfit_name = name end
    kit.same_line()
    if kit.button("Save current look", { icon = ic("save", "download", "check") }) then
        local n = view.outfit_name ~= "" and view.outfit_name or ("Outfit " .. (#store.outfits + 1))
        local replaced = false
        for _, o in ipairs(store.outfits) do
            if o.name == n then
                o.look = copy_look()
                replaced = true
            end
        end
        if not replaced then store.outfits[#store.outfits + 1] = { name = n, look = copy_look() } end
        view.outfit_name = ""
        save()
    end
    if #store.outfits == 0 then
        kit.text("No outfits yet. Try some cosmetics on and save the look.", { muted = true })
        return
    end
    for i, o in ipairs(store.outfits) do
        local count = 0
        for _ in pairs(o.look or {}) do count = count + 1 end
        kit.field(o.name, function()
            if kit.button("Wear", { kind = "primary", icon = ic("check") }) then apply_outfit(o) end
            kit.same_line()
            if kit.button("", { kind = "ghost", icon = ic("trash-2", "trash", "x") }) then
                table.remove(store.outfits, i)
                save()
            end
        end, { detail = count .. " piece(s)" })
    end
end

function on_workspace()
    local pending = #state.queue + (state.job and 1 or 0)
    kit.text(string.format("Client-side only: only you see it.   Wearing %d   |   Catalog %s   |   Queue %d   |   Last: %s",
        state.wearing, cat.loaded and tostring(#cat.entries) or "-", pending, state.last or "-"), { muted = true })
    if state.error then
        local hint = ""
        if state.error:find("inworld_preview_disabled", 1, true) then hint = " Turn on 'Allow in-world preview' in Unlisted Settings -> Privacy, then try again." end
        if state.error:find("inproc", 1, true) then hint = " The in-world preview needs host.allow_inproc." end
        if state.error:find("no_visual_slot", 1, true) then hint = " Wear an item in that slot first (e.g. a helmet for a helmet skin)." end
        kit.callout("warning", state.error .. hint, { title = "Last try-on failed" })
    end
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            kit.card("Catalog", draw_catalog)
        else
            kit.card("Selected", draw_selected)
            kit.card("Current look", draw_look)
            kit.card("Outfits", draw_outfits)
        end
    end)
end
