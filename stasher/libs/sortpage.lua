local Engine = require("engine")
local Recipe = require("sort.recipe")
local Prices = require("prices")
local Groups = require("groups")
local Surface = require("surface")
local Look = require("look")
local Pen = require("pen")

local Page = { GX = 28, GY = 172, SIDE = 640, RX = 712, RW = 500 }

local alpha = Pen.alpha
local GX, GY, SIDE = Page.GX, Page.GY, Page.SIDE
local RX, RW = Page.RX, Page.RW
local GLIDE_MS = 110
local LIST_Y, LIST_H, LIST_ROWS = 492, 36, 9
local KINDS = { blocks = "Each group in its own block", flow = "Groups together, no room between them", tight = "Too full for groups, packed tight" }
local FILLS = { { id = "col_major", label = "Columns, left to right" }, { id = "row_major", label = "Rows, top to bottom" } }

local cfg, save = nil, nil
local after = true
local spots, spots_for = {}, nil
local edges, edges_for = {}, nil
local worth, worth_for, worth_rev = {}, nil, -1
local legend_at, tabs_at = 0, 0
local query, counts, asked_for = "", {}, ""
local lit = nil

function Page.setup(config, on_change)
    cfg, save = config, on_change
end

function Page.reset()
    query, counts, asked_for, lit = "", {}, "", nil
    spots, spots_for, legend_at = {}, nil, 0
end

function Page.notches(pen, x, y, w, h)
    local n = pen:scroll(x, y, w, h)
    return n > 0 and 1 or n < 0 and -1 or 0
end

local function result_of(tab)
    local p = Engine.preview
    if not tab or not p or p.grid.record ~= tab.record then return nil end
    return p, p.result and p.result.ok and p.result or nil
end

function Page.tabs_row(pen, th, tab, stop)
    local list = Engine.sortable()
    local x = GX + 2
    tabs_at = math.clamp(tabs_at - Page.notches(pen, GX, 126, stop, 36), 0, math.max(0, #list - 1))
    for i = tabs_at + 1, #list do
        local t = list[i]
        local text = pen:fit(t.name, 130, 13, "medium")
        if x + pen:width(text, 13, "medium") > GX + stop then
            pen:text(x, 132, "+" .. #list - i + 1, 13, th.muted)
            break
        end
        local on = tab ~= nil and tab.record == t.record
        local click, w = Look.tab(pen, x, 132, text, on)
        if click and not on and not Engine.job then core.stash.show_tab({ record = t.record }, { queued = true }) end
        x += w
        local hits = counts[t.record]
        if hits then
            pen:text(x + 5, 130, tostring(hits), 11, th.accent, nil, "medium")
            x += pen:width(tostring(hits), 11, "medium") + 5
        end
        x += 24
    end
end

local function search(pen)
    query = Look.field(pen, "search", GX + SIDE - 190, 126, 190, 32, query, "Search", "search")
    if query ~= asked_for then
        asked_for = query
        counts = Engine.find(query)
    end
end

local function goal(preview, result, item)
    local pos = after and result and result.placements[item.id]
    return pos or item
end

local function glide(preview, result, dt)
    if spots_for ~= preview.grid.record then spots, spots_for = {}, preview.grid.record end
    local step = Pen.theme.reduce_motion and 1 or 1 - math.exp(-dt / GLIDE_MS)
    local moving, fresh = false, {}
    for _, item in pairs(preview.grid.by_id) do
        local key = item.x * 100 + item.y
        local to = goal(preview, result, item)
        local s = spots[key]
        if not s or s.base ~= item.base then s = { x = item.x, y = item.y, base = item.base } end
        if result or not after then
            s.x += (to.x - s.x) * step
            s.y += (to.y - s.y) * step
            if math.abs(to.x - s.x) + math.abs(to.y - s.y) < 0.02 then
                s.x, s.y = to.x, to.y
            else
                moving = true
            end
        end
        fresh[key] = s
    end
    spots = fresh
    return moving
end

local function outline(preview, result)
    local key = tostring(preview.result) .. tostring(after)
    if edges_for == key then return edges end
    edges_for, edges = key, {}
    local size, owner = preview.grid.size, {}
    for _, item in ipairs(preview.grid.items) do
        local at = goal(preview, result, item)
        for x = at.x, at.x + item.w - 1 do
            for y = at.y, at.y + item.h - 1 do owner[x * size + y] = item.group end
        end
    end
    local function get(x, y)
        if x < 0 or y < 0 or x >= size or y >= size then return nil end
        return owner[x * size + y]
    end
    local function run(along, side, shift)
        for a = 0, size - 1 do
            local from, group = nil, nil
            for b = 0, size do
                local g, n
                if along == "x" then g, n = get(b, a), get(b, a + side) else g, n = get(a, b), get(a + side, b) end
                local edge = g ~= nil and g ~= n and g or nil
                if edge ~= group then
                    if group then
                        local at = a + shift
                        edges[#edges + 1] = along == "x" and { from, at, b, at, group } or { at, from, at, b, group }
                    end
                    from, group = b, edge
                end
            end
        end
    end
    run("x", -1, 0)
    run("x", 1, 1)
    run("y", -1, 0)
    run("y", 1, 1)
    return edges
end

local function tip_lines(item, th)
    local row, color = item.row, Look.RARITY[item.rarity]
    local lines = { { item.name, color, 13.5, "semibold" } }
    if row.unique_name and row.unique_name ~= "" then lines[2] = { item.baseName, th.text2, 12 } end
    local more = item.className
    if item.ilvl > 0 then more ..= ", item level " .. item.ilvl end
    lines[#lines + 1] = { more, th.text2, 12 }
    if item.need > 0 then lines[#lines + 1] = { "Needs level " .. item.need, th.text2, 12 } end
    local value = Prices.text(Prices.divine(row))
    if value ~= "" then lines[#lines + 1] = { "Worth about " .. value, th.text2, 12 } end
    return lines
end

local function zones(pen, th, tab, cell, size, chosen)
    for _, g in ipairs(Groups.list) do
        local r = g.rect
        local home = r and Groups.tab(g, Engine.tabs)
        if home and home.record == tab.record and r.x + r.w <= size and r.y + r.h <= size then
            local on = chosen == g.uid
            pen:rect(GX + r.x * cell, GY + r.y * cell, r.w * cell, r.h * cell, { color = on and alpha(th.accent, 24) or { 255, 255, 255, 9 }, rounding = 4, border = on and alpha(th.accent, 190) or { 255, 255, 255, 70 }, border_width = 1 })
            pen:text(GX + (r.x + r.w) * cell - 7, GY + (r.y + r.h) * cell - 20, pen:fit(Groups.label(g), r.w * cell - 14, 12, "medium"), 12, on and th.accent or th.muted, "right", "medium")
        end
    end
end

function Page.board(pen, th, tab, dt, chosen)
    local preview, result = result_of(tab)
    if not preview then
        Look.board(pen, GX, GY, SIDE, SIDE, SIDE)
        local fixed = tab and tab.layout ~= "grid"
        pen:text(GX + SIDE / 2, GY + SIDE / 2 - 22, fixed and "This tab keeps its own order" or Engine.job and Engine.job.text or "Reading the tab", 15, th.text2, "center", "medium")
        if fixed then pen:text(GX + SIDE / 2, GY + SIDE / 2 + 4, "Pick one of the tabs above.", 13, th.muted, "center") end
        return nil
    end
    local size = preview.grid.size
    local cell = SIDE / size
    Look.board(pen, GX, GY, SIDE, SIDE, cell)
    zones(pen, th, tab, cell, size, chosen)
    local moving = glide(preview, result, dt)
    local grouped = result and #result.groups > 1
    local over_x, over_y
    if pen:hit(GX, GY, SIDE, SIDE) then
        over_x, over_y = (Surface.mx - pen.x) / pen.k - GX, (Surface.my - pen.y) / pen.k - GY
    end
    local hover = nil
    for _, item in pairs(preview.grid.by_id) do
        local s = spots[item.x * 100 + item.y]
        local x, y, w, h = s.x * cell, s.y * cell, item.w * cell, item.h * cell
        local over = over_x ~= nil and over_x >= x and over_x < x + w and over_y >= y and over_y < y + h
        local shine = (not lit or item.group == lit) and (query == "" or Engine.matches(item.row, query))
        Look.item(pen, item.row, GX + x, GY + y, w, h, over or query ~= "" and shine, shine and 1 or 0.22)
        if item.row.locked_in_place then pen:icon(GX + x + w - 15, GY + y + h - 15, "lock", 11, th.text2) end
        if over then hover = item end
    end
    if grouped and not moving then
        local bright = lit or hover and hover.group
        for pass = 1, 2 do
            for _, e in ipairs(outline(preview, result)) do
                local on = e[5] == bright
                if on == (pass == 2) then
                    pen:line(GX + e[1] * cell, GY + e[2] * cell, GX + e[3] * cell, GY + e[4] * cell, on and 1.5 or 1, on and alpha(th.accent, 230) or { 255, 255, 255, 58 })
                end
            end
        end
    end
    return hover, result
end

local function sums(result)
    if worth_for == result and worth_rev == Prices.rev then return worth end
    worth_for, worth_rev, worth = result, Prices.rev, { total = 0 }
    for i, g in ipairs(result.groups) do
        local n = 0
        for _, it in ipairs(g.items) do n += Prices.divine(it.row) end
        worth[i] = n
        worth.total += n
    end
    return worth
end

function Page.facts(pen, th, result)
    local y = GY + SIDE + 14
    for i, name in ipairs({ "Now", "After" }) do
        local click = Look.tab(pen, GX + 2 + (i - 1) * 50, y, name, after == (i == 2))
        if click then after = i == 2 end
    end
    if not result then return end
    local spill = result.spill or 0
    local text = #result.groups > 1 and KINDS[result.kind] or ""
    if spill > 0 then text = spill .. (spill == 1 and " item does" or " items do") .. " not fit into the drawn place" end
    pen:text(GX + SIDE - 2, y, text, 12.5, (spill > 0 or result.kind == "tight") and th.warning or th.muted, "right")
    local value = Prices.text(sums(result).total)
    local x = GX + 2
    for _, t in ipairs({
        { "To move", tostring(result.moved) },
        { "Free cells", tostring(result.after.freeCells) },
        { "Largest free block", result.before.largestFreeRectArea .. " to " .. result.after.largestFreeRectArea },
        { Prices.waiting > 0 and "Reading prices" or "Known value", value == "" and "none" or value },
    }) do
        pen:text(x, y + 42, t[1], 12, th.muted)
        local w = pen:width(t[1], 12)
        pen:text(x + w + 8, y + 41, t[2], 13, th.text, nil, "medium")
        x += w + pen:width(t[2], 13, "medium") + 34
    end
end

local function changed()
    legend_at, lit = 0, nil
    save()
end

local function choices(list, value)
    local out, label = {}, "Custom"
    for i, e in ipairs(list) do
        out[i] = { id = e.id, label = e.label, on = e.id == value }
        if e.id == value then label = e.label end
    end
    return out, label
end

local function controls(pen, th, tab, recipe)
    local y, h = 124, 44
    local right = RX + RW
    local function option(label, id, list, value, pick)
        Look.row(pen, RX, y, RW, h, label)
        local entries, text = choices(list, value)
        Look.select(pen, id, right, y + 7, 220, text, entries, function(picked)
            pick(picked)
            changed()
        end)
        y += h
    end
    local preset = nil
    for _, p in ipairs(Recipe.PRESETS) do
        if Recipe.is(recipe, p) then preset = p.id end
    end
    option("Preset", "preset", Recipe.PRESETS, preset, function(id)
        for _, p in ipairs(Recipe.PRESETS) do
            if p.id == id then Recipe.apply(recipe, p) end
        end
    end)
    option("Group by", "group", Recipe.GROUPS, recipe.group, function(id) recipe.group, recipe.first = id, {} end)
    option("Sort by", "sort", Recipe.SORTS, recipe.sort, function(id)
        if (id == "name") ~= (recipe.sort == "name") then recipe.desc = id ~= "name" end
        recipe.sort = id
    end)
    local words = recipe.sort == "name" and { "Z to A", "A to Z" } or { "High to low", "Low to high" }
    option("Direction", "direction", { { id = true, label = words[1] }, { id = false, label = words[2] } }, recipe.desc, function(id) recipe.desc = id end)
    option("Order of the groups", "order", Recipe.ORDERS, #recipe.first == 0 and recipe.order or nil, function(id) recipe.order, recipe.first = id, {} end)
    option("Fill the tab in", "fill", FILLS, recipe.fill, function(id) recipe.fill = id end)
    if tab and tab.layout == "grid" then
        Look.row(pen, RX, y, RW, h, "Use this only for " .. pen:fit(tab.name, 160, 13, "medium"))
        local key = "tab" .. tab.record
        local own = cfg.recipes[key] ~= nil
        if Look.toggle(pen, right, y + 11, own) then
            local copy = nil
            if not own then
                copy = table.clone(cfg.recipe)
                copy.first = table.clone(cfg.recipe.first)
            end
            cfg.recipes[key] = copy
            changed()
        end
    end
end

local function legend(pen, th, result, recipe)
    lit = nil
    Look.section(pen, RX, 458, RW, "Groups", result and tostring(#result.groups) or nil)
    Look.hair(pen, RX, LIST_Y - 6, RW)
    if not result then return end
    local groups, money = result.groups, sums(result)
    local more = math.max(0, #groups - LIST_ROWS)
    legend_at = math.clamp(legend_at - Page.notches(pen, RX, LIST_Y, RW, LIST_H * LIST_ROWS), 0, more)
    for n = 1, math.min(LIST_ROWS, #groups) do
        local i = n + legend_at
        local g = groups[i]
        local y = LIST_Y - 6 + (n - 1) * LIST_H
        local over = pen:hit(RX, y, RW, LIST_H)
        if over then
            lit = i
            pen:rect(RX, y + 1, RW, LIST_H - 2, { color = { 255, 255, 255, 9 }, rounding = 5 })
        end
        pen:text(RX + 8, y + 10, pen:fit(g.label, 220, 13), 13, th.text)
        pen:text(RX + 318, y + 10.5, #g.items .. (#g.items == 1 and " item" or " items"), 12.5, th.muted, "right")
        pen:text(RX + 416, y + 10.5, Prices.text(money[i]), 12.5, th.text2, "right")
        Look.hair(pen, RX, y + LIST_H, RW)
        if over and #groups > 1 and not Engine.job then
            if Look.tool(pen, RX + RW - 62, y + 5, "arrow-up", i == 1) then
                Recipe.move(recipe, groups, i, i - 1)
                save()
            end
            if Look.tool(pen, RX + RW - 34, y + 5, "arrow-down", i == #groups) then
                Recipe.move(recipe, groups, i, i + 1)
                save()
            end
        end
    end
    if more > 0 then pen:text(RX + 8, LIST_Y + LIST_H * LIST_ROWS + 4, "Scroll for " .. more .. " more", 12, th.muted) end
end

local function actions(pen, result)
    if Look.progress(pen) then return end
    local todo = result and result.moved or 0
    local click, right = Look.button(pen, 1212, 80, result and todo == 0 and "In order" or "Tidy this tab", result and todo == 0 and "check" or "layers", "primary", todo == 0)
    if click then Engine.start_sort() end
    click, right = Look.button(pen, right, 80, "Tidy all tabs", nil, nil, #Engine.sortable() == 0)
    if click then Engine.start_sort_all() end
    if Look.button(pen, right, 80, "Undo", "undo-2", nil, not Engine.can_undo()) then Engine.start_undo() end
end

function Page.tip(pen, th, hover, result, wide, tall)
    local lines = tip_lines(hover, th)
    local g = result and hover.group and result.groups[hover.group]
    if g and (#result.groups > 1 or g.own) then lines[#lines + 1] = { "Group: " .. g.label, th.accent, 12 } end
    Look.tip(pen, lines, (Surface.mx - pen.x) / pen.k, (Surface.my - pen.y) / pen.k, wide, tall)
end

function Page.draw(pen, th, dt, wide, tall)
    if not Engine.job then Engine.want_preview() end
    local tab = Engine.shown
    local recipe = Engine.recipe(tab and tab.record)
    Look.heading(pen, "Sort tabs")
    Page.tabs_row(pen, th, tab, 430)
    search(pen)
    local hover, result = Page.board(pen, th, tab, dt)
    Page.facts(pen, th, result)
    controls(pen, th, tab, recipe)
    legend(pen, th, result, recipe)
    actions(pen, result)
    if hover then Page.tip(pen, th, hover, result, wide, tall) end
end

return Page
