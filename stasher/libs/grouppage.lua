local Engine = require("engine")
local Groups = require("groups")
local SortPage = require("sortpage")
local Surface = require("surface")
local Look = require("look")
local Pen = require("pen")

local Page = {}

local alpha = Pen.alpha
local GX, GY, SIDE = SortPage.GX, SortPage.GY, SortPage.SIDE
local RX, RW = SortPage.RX, SortPage.RW
local ROWS, ROW_H, LIST_Y = 8, 40, 160
local QUICK = { "omen", "rune", "core", "essence", "currency", "waystone", "gem" }

local cfg, save = nil, nil
local chosen, top = nil, 0
local drag = nil

function Page.setup(config, on_change)
    cfg, save = config, on_change
end

function Page.reset()
    drag, top = nil, 0
end

local function selected()
    for _, g in ipairs(Groups.list) do
        if g.uid == chosen then return g end
    end
    return nil
end

local function create(kind)
    local g = { uid = cfg.next_uid, name = "", kinds = kind and { kind } or {}, words = "" }
    cfg.next_uid += 1
    Groups.list[#Groups.list + 1] = g
    chosen = g.uid
    top = math.max(0, #Groups.list - ROWS)
    save()
end

local function say(text)
    Engine.note = { kind = "warning", text = text, at = core.get_update_time() }
end

local function place(g, tab, rect)
    for _, o in ipairs(Groups.list) do
        local t = o ~= g and o.rect and Groups.tab(o, Engine.tabs)
        if t and t.record == tab.record and Groups.overlap(o.rect, rect) then return say("That place overlaps with " .. Groups.label(o) .. ".") end
    end
    g.tab, g.record, g.rect = tab.name, tab.record, rect
    save()
end

local function drawing(pen, th, tab)
    local preview = Engine.preview
    if Engine.job or not tab or not preview or preview.grid.record ~= tab.record or drag and drag.record ~= tab.record then
        drag = nil
        return
    end
    local size = preview.grid.size
    local cell = SIDE / size
    local cx = math.clamp(math.floor(((Surface.mx - pen.x) / pen.k - GX) / cell), 0, size - 1)
    local cy = math.clamp(math.floor(((Surface.my - pen.y) / pen.k - GY) / cell), 0, size - 1)
    if not drag then
        if not Surface.down or not pen:hit(GX, GY, SIDE, SIDE) then return end
        drag = { x = cx, y = cy, record = tab.record }
    end
    if Surface.down then drag.tx, drag.ty = cx, cy end
    local rect = { x = math.min(drag.x, drag.tx), y = math.min(drag.y, drag.ty), w = math.abs(drag.x - drag.tx) + 1, h = math.abs(drag.y - drag.ty) + 1 }
    local g = selected()
    if Surface.down then
        if g and rect.w * rect.h > 1 then
            pen:rect(GX + rect.x * cell, GY + rect.y * cell, rect.w * cell, rect.h * cell, { color = alpha(th.accent, 34), rounding = 4, border = th.accent, border_width = 1.5 })
            pen:text(GX + (rect.x + rect.w / 2) * cell, GY + (rect.y + rect.h / 2) * cell - 9, rect.w .. " x " .. rect.h, 14, th.text, "center", "medium")
        end
        return
    end
    drag = nil
    if rect.w * rect.h > 1 then
        if not g then return say("Pick or create a group first, then draw its place.") end
        return place(g, tab, rect)
    end
    for _, o in ipairs(Groups.list) do
        local t = o.rect and Groups.tab(o, Engine.tabs)
        if t and t.record == tab.record and Groups.overlap(o.rect, rect) then chosen = o.uid end
    end
end

local function list(pen, th, result)
    local busy = Engine.job ~= nil
    Look.section(pen, RX, 130, RW, "Groups")
    if Look.button(pen, RX + RW, 121, "New group", "plus", "flat", busy) then create() end
    Look.hair(pen, RX, LIST_Y, RW)
    if #Groups.list == 0 then
        pen:text(RX + 2, LIST_Y + 14, "Start with one of these. You can change it afterwards.", 13, th.muted)
        for i, id in ipairs(QUICK) do
            local y = LIST_Y + 42 + (i - 1) * 36
            local over, click = pen:hit(RX, y, RW, 36)
            if over then pen:rect(RX, y + 1, RW, 34, { color = { 255, 255, 255, 9 }, rounding = 5 }) end
            pen:text(RX + 8, y + 10, Groups.kind(id).label, 13, th.text)
            pen:icon(RX + RW - 26, y + 11, "plus", 14, over and th.accent or th.muted)
            Look.hair(pen, RX, y + 36, RW)
            if click and not busy then create(id) end
        end
        return
    end
    local here = {}
    for _, g in ipairs(result and result.groups or {}) do
        if g.own then here[g.own] = #g.items end
    end
    local more = math.max(0, #Groups.list - ROWS)
    top = math.clamp(top - SortPage.notches(pen, RX, LIST_Y, RW, ROWS * ROW_H), 0, more)
    for n = 1, math.min(ROWS, #Groups.list) do
        local i = n + top
        local g = Groups.list[i]
        local y = LIST_Y + (n - 1) * ROW_H
        local on = g.uid == chosen
        local over, click = pen:hit(RX, y, RW, ROW_H)
        if on or over then pen:rect(RX, y + 1, RW, ROW_H - 2, { color = { 255, 255, 255, on and 14 or 8 }, rounding = 5 }) end
        if on then pen:rect(RX, y + 10, 2, ROW_H - 20, { gradient = { th.accent2, th.accent }, vertical = true }) end
        pen:text(RX + 12, y + 12, pen:fit(Groups.label(g), 180, 13, "medium"), 13, th.text, nil, "medium")
        local tab = Groups.tab(g, Engine.tabs)
        local where = not g.tab and "Every tab" or not tab and g.tab .. " is missing" or g.rect and g.tab .. ", own place" or g.tab
        pen:text(RX + 208, y + 12.5, pen:fit(where, 130, 12.5), 12.5, g.tab and not tab and th.warning or th.muted)
        pen:text(RX + 424, y + 12.5, (here[g.uid] or 0) .. " here", 12.5, th.muted, "right")
        Look.hair(pen, RX, y + ROW_H, RW)
        if (over or on) and not busy then
            if Look.tool(pen, RX + RW - 62, y + 7, "arrow-up", i == 1) then
                Groups.list[i], Groups.list[i - 1] = Groups.list[i - 1], g
                save()
                return
            end
            if Look.tool(pen, RX + RW - 34, y + 7, "trash-2") then
                table.remove(Groups.list, i)
                save()
                return
            end
        end
        if click then chosen = g.uid end
    end
end

local function editor(pen, th)
    local g = selected()
    if not g then
        if #Groups.list > 0 then pen:text(RX + 2, 530, "Pick a group to change it.", 13, th.muted) end
        return
    end
    local y, h, right = 548, 46, RX + RW
    local busy = Engine.job ~= nil
    Look.section(pen, RX, 518, RW, pen:fit(Groups.label(g), 400, 15, "semibold"))
    Look.hair(pen, RX, y, RW)
    Look.row(pen, RX, y, RW, h, "Name")
    local name = Look.field(pen, "name" .. g.uid, right - 280, y + 8, 280, 30, g.name, Groups.label(g))
    y += h
    Look.row(pen, RX, y, RW, h, "Items")
    local kinds = {}
    for i, k in ipairs(Groups.KINDS) do kinds[i] = { id = k.id, label = k.label, on = table.find(g.kinds, k.id) ~= nil } end
    local shown = {}
    for _, id in ipairs(g.kinds) do shown[#shown + 1] = Groups.kind(id) and Groups.kind(id).label end
    Look.select(pen, "kinds", right, y + 8, 280, #shown > 0 and table.concat(shown, ", ") or "Choose items", kinds, function(id)
        if Engine.job then return end
        local at = table.find(g.kinds, id)
        if at then table.remove(g.kinds, at) else g.kinds[#g.kinds + 1] = id end
        save()
    end, true)
    y += h
    Look.row(pen, RX, y, RW, h, "Only with these words")
    local words = Look.field(pen, "words" .. g.uid, right - 280, y + 8, 280, 30, g.words, "sapphire, greater rune")
    if not busy and (name ~= g.name or words ~= g.words) then
        g.name, g.words = name, words
        save()
    end
    y += h
    Look.row(pen, RX, y, RW, h, "Stash tab")
    local entries, seen = { { id = 0, label = "Every tab", on = g.tab == nil } }, {}
    for i, t in ipairs(Engine.tabs) do
        if not t.remove_only and not seen[t.name] then
            seen[t.name] = true
            entries[#entries + 1] = { id = i, label = t.name, on = t.name == g.tab }
        end
    end
    Look.select(pen, "tab", right, y + 8, 280, g.tab or "Every tab", entries, function(i)
        local t = Engine.tabs[i]
        if Engine.job or (t and t.name) == g.tab then return end
        g.rect = nil
        g.tab, g.record = t and t.name, t and t.record
        save()
        if t and t.layout == "grid" and Engine.open then core.stash.show_tab({ record = t.record }, { queued = true }) end
    end)
    y += h
    Look.row(pen, RX, y, RW, h, "Place in the tab")
    if g.rect then
        pen:text(right - 34, y + 15, g.rect.w .. " x " .. g.rect.h .. " cells", 13, th.text2, "right")
        if Look.tool(pen, right - 26, y + 10, "x", busy) then
            g.rect = nil
            save()
        end
    else
        pen:text(right - 2, y + 15, "Drag a rectangle on the tab", 13, th.accent, "right")
    end
end

local function actions(pen, result)
    if Look.progress(pen) then return end
    local homes = false
    for _, g in ipairs(Groups.list) do homes = homes or Groups.tab(g, Engine.tabs) ~= nil end
    local click, right = Look.button(pen, 1212, 80, "Collect and sort", "layers", "primary", not homes)
    if click then Engine.start_gather() end
    if Look.button(pen, right, 80, "Tidy this tab", nil, nil, not result or result.moved == 0) then Engine.start_sort() end
end

function Page.draw(pen, th, dt, wide, tall)
    if not Engine.job then Engine.want_preview() end
    local tab = Engine.shown
    Look.heading(pen, "My groups")
    SortPage.tabs_row(pen, th, tab, SIDE)
    local hover, result = SortPage.board(pen, th, tab, dt, chosen)
    drawing(pen, th, tab)
    SortPage.facts(pen, th, result)
    list(pen, th, result)
    editor(pen, th)
    actions(pen, result)
    if hover and not drag then SortPage.tip(pen, th, hover, result, wide, tall) end
end

return Page
