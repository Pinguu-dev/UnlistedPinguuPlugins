local Engine = require("engine")
local Rules = require("rules")

local kit = core.ui.kit
local Ui = {}

local BAG_W, BAG_H = 12, 5
local BAG_CELL_MAX = 52
local MISSING_ROWS = 5
local NOTE_MS = 12000
local ART_PER_FRAME = 8
local RARITY = {
    normal = { 200, 200, 200, 255 }, magic = { 136, 136, 255, 255 }, rare = { 255, 255, 119, 255 }, unique = { 200, 110, 50, 255 },
}
local PALETTE = {
    { 94, 172, 255, 255 }, { 120, 220, 150, 255 }, { 255, 183, 77, 255 }, { 206, 147, 255, 255 },
    { 77, 208, 225, 255 }, { 255, 138, 160, 255 }, { 212, 225, 87, 255 }, { 161, 136, 255, 255 },
}
local STAY = "Leave in the inventory"

local cfg, save, open = nil, nil, nil
local open_rule = nil
local art, art_left = {}, 0

function Ui.setup(config, on_change, on_open)
    cfg, save, open = config, on_change, on_open
end

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local function item_art(row)
    local key = row.visual_id
    if key == nil then return nil end
    if art[key] == nil then
        if art_left <= 0 then return nil end
        art_left -= 1
        local ok, v = pcall(core.data.get, "ItemVisualIdentity:" .. tostring(key))
        art[key] = ok and type(v) == "table" and v.DDSFile or false
    end
    return art[key] or nil
end

local function tab_names()
    local out, seen = {}, {}
    for _, t in ipairs(Engine.tabs) do
        if not t.remove_only and not seen[t.name] then
            seen[t.name] = true
            out[#out + 1] = t.name
        end
    end
    return out
end

local function index_of(list, value)
    for i, v in ipairs(list) do
        if v == value then return i end
    end
    return nil
end

local function group_color(label)
    local n = 0
    for _, g in ipairs(Engine.groups) do
        if not g.stay then
            n += 1
            if g.label == label then return PALETTE[(n - 1) % #PALETTE + 1] end
        end
    end
    return PALETTE[1]
end

local function draw_grid(p, cols, rows, cell, th)
    p:rect(0, 0, cols * cell, rows * cell, { color = { 8, 9, 16, 200 }, rounding = 6, border = alpha(th.muted, 70), border_width = 1 })
    for x = 1, cols - 1 do p:line(x * cell, 0, x * cell, rows * cell, { color = alpha(th.muted, 32) }) end
    for y = 1, rows - 1 do p:line(0, y * cell, cols * cell, y * cell, { color = alpha(th.muted, 32) }) end
end

local function draw_item(p, row, x, y, w, h, color, hovered, faded)
    p:rect(x + 1, y + 1, w - 2, h - 2, {
        color = alpha(color, hovered and 80 or faded and 14 or 34), rounding = 4, border = alpha(color, hovered and 255 or faded and 60 or 150), border_width = 1,
    })
    local path = item_art(row)
    if path then
        local opts = { width = w - 6, height = h - 6, tint = { 255, 255, 255, faded and 90 or 255 } }
        if row.class == "LifeFlask" or row.class == "ManaFlask" then opts.uv = { 0, 0, 1 / 3, 1 } end
        p:image(x + 3, y + 3, path, opts)
    end
    if (row.stack or 1) > 1 then p:text(x + 4, y + 2, tostring(row.stack), { size = 11, font = "semibold", color = { 255, 255, 255, 255 }, shadow = true }) end
end

local function draw_tip(p, lines, th)
    local mx, my = p:mouse()
    if not mx then return end
    local w, h = 0, 12
    for _, l in ipairs(lines) do
        local lw, lh = p:measure(l[1], { size = l[3], font = l[4] })
        w, l.h = math.max(w, lw), lh + 3
        h += l.h
    end
    w += 20
    local pw, ph = p:size()
    local x = math.max(0, math.min(mx + 14, pw - w))
    local y = my + 18
    if y + h > ph then y = math.max(0, my - h - 6) end
    p:rect(x, y, w, h, { color = { 12, 12, 17, 248 }, rounding = 6, border = alpha(th.muted, 140), border_width = 1 })
    y += 6
    for _, l in ipairs(lines) do
        p:text(x + 10, y, l[1], { size = l[3], font = l[4], color = l[2] })
        y += l.h
    end
end

local function item_lines(row, th)
    local color = RARITY[row.rarity] or RARITY.normal
    local lines = {}
    if row.unique_name and row.unique_name ~= "" then lines[1] = { tostring(row.unique_name), color, 14, "semibold" } end
    lines[#lines + 1] = { tostring(row.name), color, 13, "semibold" }
    lines[#lines + 1] = { tostring(row.class_name or row.class), th.muted, 12, "regular" }
    return lines
end

local function draw_bag()
    local th = core.ui.theme()
    local cell = math.min(BAG_CELL_MAX, math.floor(((kit.width() or 520) - 2) / BAG_W))
    kit.canvas(BAG_W * cell, BAG_H * cell, function(p)
        draw_grid(p, BAG_W, BAG_H, cell, th)
        local tip, taken = nil, {}
        for _, plan in ipairs(Engine.plan) do
            local row = plan.row
            local x, y, w, h = row.x * cell, row.y * cell, (row.w or 1) * cell, (row.h or 1) * cell
            for cx = row.x, row.x + (row.w or 1) - 1 do
                for cy = row.y, row.y + (row.h or 1) - 1 do taken[cx .. "," .. cy] = true end
            end
            local over, clicked = p:hit(x, y, w, h)
            local color = plan.stay and th.muted or group_color(plan.label)
            draw_item(p, row, x, y, w, h, color, over, plan.stay)
            if plan.stay and plan.label == "Locked" then p:icon(x + w - 17, y + h - 17, "lock", { size = 13, color = th.warning }) end
            if over then
                tip = item_lines(row, th)
                tip[#tip + 1] = { plan.unset and "Stays here: pick a tab below" or plan.stay and "Stays here: " .. plan.label or "Goes to " .. plan.label, color, 12, "semibold" }
                if plan.by then tip[#tip + 1] = { "Because of: " .. plan.by, th.muted, 12, "regular" } end
                tip[#tip + 1] = { plan.label == "Locked" and "Click to unlock" or "Click to lock", th.muted, 12, "regular" }
            end
            if clicked and not Engine.job then
                Engine.toggle_lock(row)
                save()
            end
        end
        for cx = 0, BAG_W - 1 do
            for cy = 0, BAG_H - 1 do
                local key = cx .. "," .. cy
                if not taken[key] then
                    local over, clicked = p:hit(cx * cell, cy * cell, cell, cell)
                    if over then p:rect(cx * cell + 1, cy * cell + 1, cell - 2, cell - 2, { color = alpha(th.text, 16), rounding = 4 }) end
                    if cfg.locked[key] then p:icon((cx + 0.5) * cell - 7, (cy + 0.5) * cell - 7, "lock", { size = 14, color = alpha(th.warning, 170) }) end
                    if clicked and not Engine.job then
                        Engine.toggle_lock({ x = cx, y = cy })
                        save()
                    end
                end
            end
        end
        if tip then draw_tip(p, tip, th) end
    end)
end

local function action(label, icon, run)
    local job = Engine.job
    if job then
        if kit.button("Stop", { kind = "danger", icon = "x" }) then Engine.stop() end
        kit.same_line()
        kit.text(job.text .. (job.total > 0 and "  " .. job.done .. " / " .. job.total or ""), { muted = true })
        kit.space(4)
        kit.meter(job.total > 0 and job.done / job.total or 0)
    elseif kit.button(label, { kind = "primary", icon = icon }) then
        run()
    end
end

local function bag_card()
    kit.card("Inventory", function()
        draw_bag()
        kit.space(8)
        local n = Engine.to_stash()
        action(n > 0 and "Stash " .. n .. (n == 1 and " item" or " items") or "Stash inventory", "download", Engine.start_stash)
        if not Engine.job then
            kit.same_line()
            kit.text("Click an item or a cell to lock it.", { muted = true })
        end
    end)
end

local function new_uid()
    cfg.next_uid += 1
    return cfg.next_uid - 1
end

local function missing_card()
    if #Engine.missing == 0 then return end
    kit.card("Needs a tab", function()
        local names = tab_names()
        for i = 1, math.min(#Engine.missing, MISSING_ROWS) do
            local need = Engine.missing[i]
            kit.field(need.label .. "  " .. need.count, function()
                local ch, pick = kit.dropdown("need_" .. need.label, names, 0, { placeholder = #names > 0 and "Pick a tab" or "Open your stash once" })
                if ch and names[pick] then
                    Rules.assign(cfg.rules, need, names[pick], new_uid)
                    save()
                end
            end)
        end
        if #Engine.missing > MISSING_ROWS then kit.text("And " .. #Engine.missing - MISSING_ROWS .. " more item types.", { muted = true }) end
    end)
end

local function targets_card()
    kit.card("Where it goes", function()
        if #Engine.groups == 0 then
            kit.empty("package", "Your inventory is empty")
            return
        end
        kit.list("targets", #Engine.groups, function(i)
            local g = Engine.groups[i]
            return {
                title = g.label, detail = g.count .. (g.count == 1 and " item" or " items"),
                icon = g.stay and "minus" or "package", icon_color = g.stay and core.ui.theme().muted or group_color(g.label),
            }
        end, { fill = true })
    end)
end

local function add_rule(cat)
    local rule = { uid = new_uid(), cat = cat, text = "", tabs = {}, enabled = true }
    Rules.insert(cfg.rules, rule)
    open_rule = tostring(rule.uid)
    save()
end

local function rule_body(i)
    local rule = cfg.rules[i]
    if not rule then return end
    local names = tab_names()
    kit.field("Stash tabs", function()
        local ch, pick = kit.dropdown("tab_" .. rule.uid, names, 0, { placeholder = #names > 0 and "Add a tab" or "Open your stash once" })
        if ch and names[pick] and not index_of(rule.tabs, names[pick]) then
            rule.tabs[#rule.tabs + 1] = names[pick]
            save()
        end
    end, { detail = "Filled from left to right" })
    local gone = kit.chips("tabs_" .. rule.uid, rule.tabs)
    if gone then
        table.remove(rule.tabs, gone)
        save()
    end
    kit.field("Only with text", function()
        local ch, text = kit.input("text_" .. rule.uid, rule.text, { hint = rule.cat == "any" and "Needed, e.g. splinter" or "Name, type or rarity" })
        if ch then
            rule.text = text
            save()
        end
    end)
end

local function rules_card()
    kit.card("Rules", function()
        if #cfg.rules == 0 then
            kit.empty("list", "No rules yet", #Engine.tabs > 0 and "Let Stasher suggest rules from your tab names, or add one." or "Open your stash once so Stasher learns your tabs.")
        else
            local rows = {}
            for i, r in ipairs(cfg.rules) do
                local c = Rules.category(r.cat)
                local found = false
                for _, n in ipairs(r.tabs) do found = found or #Engine.tabs_named(n) > 0 end
                rows[i] = {
                    key = tostring(r.uid), title = c.label .. (r.text ~= "" and ": " .. r.text or ""), icon = c.icon, enabled = r.enabled,
                    detail = #r.tabs > 0 and table.concat(r.tabs, ", ") or "Pick a tab", status = not found and core.ui.theme().warning or nil,
                    tooltip = not found and "None of these tabs is in your stash" or nil,
                }
            end
            local ev = kit.sortable("rules", rows, { open = open_rule, toggle = true, removable = true, body = rule_body })
            if ev then
                if ev.kind == "move" then
                    table.insert(cfg.rules, ev.to, table.remove(cfg.rules, ev.from))
                elseif ev.kind == "toggle" then
                    cfg.rules[ev.index].enabled = ev.value
                elseif ev.kind == "remove" then
                    table.remove(cfg.rules, ev.index)
                elseif ev.kind == "open" then
                    open_rule = open_rule ~= ev.key and ev.key or nil
                end
                if ev.kind ~= "open" then save() end
            end
        end
        kit.space(6)
        local labels = {}
        for i, c in ipairs(Rules.CATEGORIES) do labels[i] = c.label end
        local ch, i = kit.dropdown("add_rule", labels, 0, { placeholder = "Add a rule for", width = 220 })
        if ch and Rules.CATEGORIES[i] then add_rule(Rules.CATEGORIES[i].id) end
        if #Engine.tabs > 0 then
            kit.same_line()
            if kit.button("Suggest rules", { kind = "secondary", icon = "sparkles" }) then
                local n = Rules.suggest(cfg.rules, Engine.tabs, new_uid)
                Engine.note = {
                    kind = n > 0 and "success" or "info", at = core.get_update_time(),
                    text = n > 0 and n .. (n == 1 and " rule" or " rules") .. " added from your tab names." or #Engine.missing > 0 and "Your tab names match nothing else. Pick the tab under Needs a tab." or "Your tab names match nothing else.",
                }
                save()
            end
        end
    end)
end

local function switch_row(label, key)
    local ch, v = kit.toggle(label, cfg[key])
    if ch then
        cfg[key] = v
        save()
    end
end

local function options_card()
    kit.card("Everything else", function()
        switch_row("Items without a rule use the in-game affinities", "affinity")
        kit.field("Rest and overflow", function()
            local names = tab_names()
            if cfg.rest ~= "" and not index_of(names, cfg.rest) then table.insert(names, 1, cfg.rest) end
            table.insert(names, 1, STAY)
            local ch, i = kit.dropdown("rest", names, index_of(names, cfg.rest) or 1)
            if ch then
                cfg.rest = i > 1 and names[i] or ""
                save()
            end
        end)
        switch_row("Tidy the filled tabs afterwards", "tidy")
        switch_row("Close the stash when done", "close")
        kit.field("Pause between moves", function()
            local ch, v = kit.number("delay", cfg.delay, { min = 0, max = 1000, step = 20, unit = "ms" })
            if ch then
                cfg.delay = v
                save()
            end
        end)
    end)
end

local function stash_page()
    kit.columns({ 1, 1 }, function(i)
        if i == 1 then
            bag_card()
            missing_card()
            targets_card()
        else
            rules_card()
            options_card()
        end
    end)
end

function Ui.draw()
    art_left = ART_PER_FRAME
    kit.heading("Stasher", { icon = "package" })
    if kit.button("Open Stasher in game", { kind = "primary", icon = "layers" }) then open() end
    kit.same_line()
    kit.text("Sort tabs into groups, find items and stash everything away.", { muted = true })
    kit.space(6)
    local note = Engine.note
    if note and core.get_update_time() - note.at < NOTE_MS then
        kit.callout(note.kind, note.text)
        kit.space(6)
    end
    stash_page()
end

return Ui
