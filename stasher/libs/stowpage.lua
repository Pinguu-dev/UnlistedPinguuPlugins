local Engine = require("engine")
local Rules = require("rules")
local Surface = require("surface")
local Look = require("look")
local Pen = require("pen")

local Page = {}

local alpha = Pen.alpha
local COLS, ROWS, CELL = 12, 5, 53
local GX, GY = 28, 160
local LW = COLS * CELL
local RX, RW = 712, 500
local TARGETS = 6
local ROW_H = 33
local OPTIONS = { { "affinity", "Use the in-game tab affinities" }, { "tidy", "Tidy the filled tabs afterwards" }, { "close", "Close the stash when done" } }

local cfg, save = nil, nil
local lit = nil

function Page.setup(config, on_change)
    cfg, save = config, on_change
end

local function new_uid()
    cfg.next_uid += 1
    return cfg.next_uid - 1
end

local function rule_of(cat)
    for i, r in ipairs(cfg.rules) do
        if r.cat == cat and (r.text or "") == "" then return r, i end
    end
    return nil
end

local function toggle(cat, name)
    local rule, at = rule_of(cat)
    if not rule then
        Rules.insert(cfg.rules, { uid = new_uid(), cat = cat, text = "", tabs = { name }, enabled = true })
    else
        local i = table.find(rule.tabs, name)
        if i then table.remove(rule.tabs, i) else rule.tabs[#rule.tabs + 1] = name end
        rule.enabled = true
        if #rule.tabs == 0 then table.remove(cfg.rules, at) end
    end
    save()
end

local function bag(pen, th)
    Look.section(pen, GX, 130, LW, "Inventory", "Click an item or a cell to lock it")
    Look.board(pen, GX, GY, LW, ROWS * CELL, CELL)
    local hover, taken = nil, {}
    for _, plan in ipairs(Engine.plan) do
        local row = plan.row
        local w, h = row.w or 1, row.h or 1
        for cx = row.x, row.x + w - 1 do
            for cy = row.y, row.y + h - 1 do taken[cx .. "," .. cy] = true end
        end
        local x, y = GX + row.x * CELL, GY + row.y * CELL
        local over, click = pen:hit(x, y, w * CELL, h * CELL)
        local shine = not lit or lit == plan.label
        Look.item(pen, row, x, y, w * CELL, h * CELL, over, not shine and 0.22 or plan.stay and 0.45 or 1)
        if plan.label == "Locked" then pen:icon(x + w * CELL - 17, y + h * CELL - 17, "lock", 12, th.text2) end
        if over then hover = plan end
        if click and not Engine.job then
            Engine.toggle_lock(row)
            save()
        end
    end
    for cx = 0, COLS - 1 do
        for cy = 0, ROWS - 1 do
            local key = cx .. "," .. cy
            if not taken[key] then
                local x, y = GX + cx * CELL, GY + cy * CELL
                local over, click = pen:hit(x, y, CELL, CELL)
                if over then pen:rect(x + 1, y + 1, CELL - 2, CELL - 2, { color = { 255, 255, 255, 10 }, rounding = 3 }) end
                if cfg.locked[key] then pen:icon(x + CELL / 2 - 7, y + CELL / 2 - 7, "lock", 14, th.muted) end
                if click and not Engine.job then
                    Engine.toggle_lock({ x = cx, y = cy })
                    save()
                end
            end
        end
    end
    return hover
end

local function targets(pen, th)
    local top, h = 480, 38
    Look.section(pen, GX, 448, LW, "Destinations")
    Look.hair(pen, GX, top - 4, LW)
    lit = nil
    if #Engine.groups == 0 then
        pen:text(GX + 2, top + 10, "Your inventory is empty.", 13, th.muted)
        return
    end
    for i = 1, math.min(#Engine.groups, TARGETS) do
        local g = Engine.groups[i]
        local y = top - 4 + (i - 1) * h
        if pen:hit(GX, y, LW, h) then
            lit = g.label
            pen:rect(GX, y + 1, LW, h - 2, { color = { 255, 255, 255, 9 }, rounding = 5 })
        end
        pen:text(GX + 8, y + 11, pen:fit(g.stay and "Stays in the inventory" or g.label, 300, 13, "medium"), 13, g.stay and th.muted or th.text, nil, "medium")
        if g.stay then pen:text(GX + 360, y + 11.5, g.label, 12.5, th.muted) end
        pen:text(GX + LW - 8, y + 11.5, g.count .. (g.count == 1 and " item" or " items"), 12.5, th.muted, "right")
        Look.hair(pen, GX, y + h, LW)
    end
end

local function options(pen)
    local y, h = 740, 42
    Look.hair(pen, GX, y, LW)
    for _, o in ipairs(OPTIONS) do
        Look.row(pen, GX, y, LW, h, o[2])
        if Look.toggle(pen, GX + LW - 2, y + 10, cfg[o[1]]) then
            cfg[o[1]] = not cfg[o[1]]
            save()
        end
        y += h
    end
end

local function categories(pen, th)
    Look.section(pen, RX, 130, RW, "Which items go where")
    local missing = {}
    for _, m in ipairs(Engine.missing) do missing[m.cat] = (missing[m.cat] or 0) + m.count end
    local names, seen = {}, {}
    for _, t in ipairs(Engine.tabs) do
        if not t.remove_only and not seen[t.name] then
            seen[t.name] = true
            names[#names + 1] = t.name
        end
    end
    local y = GY
    Look.hair(pen, RX, y, RW)
    for _, c in ipairs(Rules.CATEGORIES) do
        if c.id ~= "any" then
            local rule = rule_of(c.id)
            local lost = false
            local entries = {}
            for _, name in ipairs(rule and rule.tabs or {}) do
                if not seen[name] then
                    lost = true
                    entries[#entries + 1] = { id = name, label = name .. " (missing)", on = true }
                end
            end
            for _, name in ipairs(names) do entries[#entries + 1] = { id = name, label = name, on = rule ~= nil and table.find(rule.tabs, name) ~= nil } end
            Look.row(pen, RX, y, RW, ROW_H, c.label)
            local need = not rule and missing[c.id]
            if lost or need then pen:text(RX + RW - 212, y + 9, lost and "Tab is missing" or need .. " without a tab", 12, th.warning, "right") end
            local text = rule and table.concat(rule.tabs, ", ") or "None"
            Look.select(pen, "rule" .. c.id, RX + RW, y + 2, 200, #names == 0 and "Open your stash once" or text, entries, function(name)
                if not Engine.job then toggle(c.id, name) end
            end, true, rule and "set" or "none")
            y += ROW_H
        end
    end
end

local function actions(pen)
    if Look.progress(pen) then return end
    local n = Engine.to_stash()
    local click, right = Look.button(pen, 1212, 80, n == 0 and "Nothing to stash" or "Stash " .. n .. (n == 1 and " item" or " items"), "download", "primary", n == 0)
    if click then Engine.start_stash() end
    if Look.button(pen, right, 80, "Suggest from tab names", nil, nil, #Engine.tabs == 0) then
        local added = Rules.suggest(cfg.rules, Engine.tabs, new_uid)
        Engine.note = { kind = added > 0 and "success" or "info", at = core.get_update_time(), text = added > 0 and added .. (added == 1 and " rule" or " rules") .. " added from your tab names." or "Your tab names match nothing else." }
        save()
    end
end

function Page.draw(pen, th, _, wide, tall)
    Look.heading(pen, "Stash away")
    local hover = bag(pen, th)
    targets(pen, th)
    options(pen)
    categories(pen, th)
    actions(pen)
    if hover then
        local row = hover.row
        local named = row.unique_name and row.unique_name ~= ""
        local lines = { { tostring(named and row.unique_name or row.name), Look.RARITY[Look.NAMED[row.rarity] or 0], 13.5, "semibold" } }
        if named then lines[2] = { tostring(row.name), th.text2, 12 } end
        lines[#lines + 1] = { hover.unset and "Stays here, it has no tab yet" or hover.stay and "Stays here: " .. hover.label or "Goes to " .. hover.label, hover.stay and th.text2 or th.accent, 12 }
        if hover.by then lines[#lines + 1] = { hover.by, alpha(th.text2, 200), 12 } end
        Look.tip(pen, lines, (Surface.mx - pen.x) / pen.k, (Surface.my - pen.y) / pen.k, wide, tall)
    end
end

return Page
