local D = require("draw")
local W = require("bot.widgets")
local Store = require("bot.store")
local Pictures = require("bot.pictures")
local Bot = require("bot.init")
local Nav = require("nav")

local Parts = {}

local kit = require("kit")
local faded = D.faded

local GAP = 8
local PAD = 10
local opened = {}

local function draw_tile(theme, tile, height)
    local clicked, toggled = false, false
    kit.canvas(nil, height, function(p)
        local w, h = p:size()
        local size = math.min(h - PAD * 2, 44)
        if tile.on ~= nil then
            local _, hit = p:hit(w - 50, h / 2 - 15, 48, 30)
            toggled = hit
        end
        local _, hit = p:hit(0, 0, w, h)
        clicked = hit and not toggled
        local over = D.inside(p, 0, 0, w, h)
        p:rect(0, 0, w, h, {
            color = tile.selected and faded(theme.accent, 32) or over and faded(theme.muted, 30) or { 0, 0, 0, 40 }, rounding = 10,
            border = tile.selected and faded(theme.accent, 190) or faded(theme.muted, 40), border_width = 1,
        })
        Pictures.draw(p, PAD, (h - size) / 2, size, tile.picture, tile.icon, tile.selected and theme.accent or theme.text2, tile.on == false and 110 or 255)
        local x = PAD * 2 + size
        local right = w - PAD
        if tile.on ~= nil then
            D.switch(p, w - 44, h / 2 - 9, tile.on, theme)
            right = w - 54
        end
        local font = { size = 13, font = "semibold" }
        local lines = tile.text and D.wrap(p, tile.text, right - x, h >= 64 and 2 or 1, { size = 11 }) or {}
        local top = (h - 18 - #lines * 14) / 2
        p:text(x, top, D.fit(p, tile.title, right - x, font), { size = 13, font = "semibold", color = tile.on == false and theme.text2 or theme.text })
        for i, line in ipairs(lines) do
            p:text(x, top + 4 + i * 14, line, { size = 11, color = tile.text_color or theme.muted })
        end
    end)
    return clicked, toggled
end

function Parts.tiles(list, opts)
    if kit.links(list) then return nil, nil end
    opts = opts or {}
    local theme = core.ui.theme()
    local clicked, toggled = nil, nil
    kit.grid(#list, function(i)
        local c, t = draw_tile(theme, list[i], opts.height or 68)
        if c then clicked = i end
        if t then toggled = i end
    end, { min = opts.min or 220, gap = GAP })
    return clicked, toggled
end

function Parts.more(id, label, body)
    local on = opened[id] == true
    core.imgui.push_id("more_" .. id)
    if kit.button(on and "Show less" or label or "More options", { kind = "ghost", icon = W.icon(on and "chevron-up" or "chevron-down") }) then opened[id] = not on end
    core.imgui.pop_id()
    kit.reveal("more_" .. id, on, body)
end

local LINK_H = 44

function Parts.link(title, text, page, part, opts)
    if kit.running() then return end
    opts = opts or {}
    local theme = core.ui.theme()
    local clicked = false
    kit.canvas(nil, LINK_H, function(p)
        local w, h = p:size()
        local over, hit = p:hit(0, 0, w, h)
        clicked = hit
        local color = opts.color or theme.accent
        p:rect(0, 0, w, h, { color = over and faded(theme.muted, 30) or { 0, 0, 0, 40 }, rounding = 10, border = faded(opts.color or theme.muted, opts.color and 120 or 40), border_width = 1 })
        p:icon(13, h / 2 - 9, W.icon(opts.icon or Nav.BY_ID[page].icon) or "map", { size = 18, color = color })
        p:text(43, text and 6 or 13, D.fit(p, title, w - 76, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = theme.text })
        if text then p:text(43, 24, D.fit(p, text, w - 76, { size = 11 }), { size = 11, color = theme.muted }) end
        p:icon(w - 26, h / 2 - 7, "chevron-right", { size = 14, color = over and theme.text or theme.muted })
    end)
    if clicked then Nav.open(page, part) end
end

function Parts.views(id, views, open)
    local names, index = {}, 1
    for i, v in ipairs(views) do
        names[i] = v.title
        if v.id == open then index = i end
    end
    local _, chosen = kit.segmented("views_" .. id, names, index)
    kit.space(4)
    return views[chosen].id, views[chosen]
end

local SWITCH_H = 36

local function draw_switch(theme, item, on)
    local clicked = false
    kit.canvas(nil, SWITCH_H, function(p)
        local w, h = p:size()
        local over, hit = p:hit(0, 0, w, h)
        clicked = hit
        p:rect(0, 0, w, h, {
            color = on and faded(theme.accent, over and 44 or 26) or over and faded(theme.muted, 30) or { 0, 0, 0, 40 }, rounding = 9,
            border = on and faded(theme.accent, 120) or faded(theme.muted, 40), border_width = 1,
        })
        local x = 12
        local icon = W.icon(item.icon)
        if icon then
            p:icon(x, h / 2 - 8, icon, { size = 16, color = on and theme.accent or theme.muted })
            x = 36
        end
        p:text(x, h / 2 - 9, D.fit(p, item.label, w - x - 52, { size = 13 }), { size = 13, color = on and theme.text or theme.text2 })
        D.switch(p, w - 44, h / 2 - 9, on, theme)
    end)
    if clicked and item.detail then kit.tooltip(item.detail) end
    return clicked
end

function Parts.switches(list, opts)
    if kit.running() then
        for _, item in ipairs(list) do W.toggle(item.t, item.key, item.label, item.detail) end
        return
    end
    local theme = core.ui.theme()
    kit.grid(#list, function(i)
        local item = list[i]
        local on = item.t[item.key] == true
        if draw_switch(theme, item, on) then
            item.t[item.key] = not on
            Store.touch()
        end
    end, { min = opts and opts.min or 200, gap = GAP })
    kit.space(2)
end

function Parts.matrix(id, columns, rows)
    if kit.running() then
        for _, r in ipairs(rows) do
            for i, cell in ipairs(r) do
                if cell.unit then
                    W.number(cell.t, cell.key, r.label .. ": " .. columns[i], cell)
                else
                    W.toggle(cell.t, cell.key, r.label .. ": " .. columns[i])
                end
            end
        end
        return
    end
    local theme = core.ui.theme()
    local ratios = { 1.5 }
    for i = 1, #columns do ratios[i + 1] = 1 end
    kit.columns(ratios, function(i)
        if i > 1 then kit.text(columns[i - 1], { muted = true }) end
    end)
    for n, r in ipairs(rows) do
        kit.columns(ratios, function(i)
            if i == 1 then
                kit.canvas(nil, 32, function(p)
                    local w, h = p:size()
                    p:text(0, h / 2 - 9, D.fit(p, r.label, w, { size = 13 }), { size = 13, color = theme.text })
                end)
                return
            end
            local cell = r[i - 1]
            if not cell then return end
            local name = id .. "_" .. n .. "_" .. i .. "##" .. cell.key
            if cell.unit then
                local ch, v = kit.number(name, cell.t[cell.key] or 0, { min = cell.min, max = cell.max, step = cell.step, unit = cell.unit, width = math.min(130, kit.width()) })
                if ch then
                    cell.t[cell.key] = v
                    Store.touch()
                end
            else
                kit.space(6)
                local ch, v = kit.switch(name, cell.t[cell.key] == true)
                if ch then
                    cell.t[cell.key] = v
                    Store.touch()
                end
            end
        end)
    end
end

function Parts.intro(picture, icon, text)
    local theme = core.ui.theme()
    kit.canvas(nil, 56, function(p)
        local w, h = p:size()
        Pictures.draw(p, 0, 4, 48, picture, icon, theme.accent)
        local lines = D.wrap(p, text, w - 62, 3, { size = 12 })
        local top = (h - #lines * 16) / 2
        for i, line in ipairs(lines) do p:text(62, top + (i - 1) * 16, line, { size = 12, color = theme.text2 }) end
    end)
    kit.space(4)
end

function Parts.set_module(m, on)
    Store.module(m.id).enabled = on
    Store.touch()
end

function Parts.module(m, look)
    local mc = Store.module(m.id)
    core.imgui.push_id("mod_" .. m.id)
    kit.card(look.title or m.name, function()
        Parts.intro(look.picture, look.icon or m.icon, look.long or m.text or "")
        local on = Bot.enabled(m)
        kit.field("Use it", function()
            local ch, v = kit.switch("mod_" .. m.id, on)
            if ch then Parts.set_module(m, v) end
        end)
        if m.settings then
            kit.reveal("settings_" .. m.id, on, function()
                local ok, err = pcall(m.settings, mc, W)
                if not ok then kit.callout("error", "These settings could not be shown: " .. tostring(err)) end
            end)
        end
    end)
    core.imgui.pop_id()
end

return Parts
