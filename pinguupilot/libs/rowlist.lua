local D = require("draw")
local Pictures = require("bot.pictures")

local R = {}

local kit = require("kit")
local faded = D.faded

local ROW_H = 54
local GRIP_W = 30
local LEFT_MOUSE = 0x01

local drag = nil
local was_down = {}

local function draw_row(id, row, i, opts, down)
    local theme = core.ui.theme()
    local event = nil
    local is_open = opts.open == row.key
    kit.canvas(nil, ROW_H, function(p)
        local w, h = p:size()
        local mid = h / 2
        local over = D.inside(p, 0, 0, w, h)
        local on = row.enabled ~= false
        local mine = drag ~= nil and drag.id == id
        local held = mine and drag.key == row.key
        p:rect(0, 0, w, h, { color = held and faded(theme.accent, 45) or is_open and faded(theme.accent, 22) or over and faded(theme.muted, 30) or { 0, 0, 0, 40 },
            rounding = 8, border = held and theme.accent or faded(theme.muted, 40), border_width = 1 })
        for dot = 0, row.fixed and -1 or 5 do
            p:circle(13 + dot % 2 * 6, mid - 6 + dot // 2 * 6, 1.5, { color = faded(theme.muted, over and 255 or 110) })
        end
        if row.fixed then
            event = nil
        elseif down and not was_down[id] and D.inside(p, 0, 0, GRIP_W, h) then
            drag = { id = id, key = row.key }
            event = { kind = "grab" }
        elseif down and mine and not held and over then
            event = { kind = "move", to = i }
        end

        p:rect(34, 7, 40, 40, { color = { 0, 0, 0, 90 }, rounding = 6, border = row.ready and theme.success or faded(theme.muted, 60), border_width = row.ready and 2 or 1 })
        Pictures.draw(p, 36, 9, 36, row.picture, row.icon, theme.muted, on and 255 or 90)

        local right = w - 12
        p:icon(right - 16, mid - 8, is_open and "chevron-down" or "chevron-right", { size = 16, color = theme.muted })
        right -= 30
        local toggled = false
        if row.enabled ~= nil then
            local _, clicked = p:hit(right - 38, mid - 13, 42, 26)
            toggled = clicked
            D.switch(p, right - 34, mid - 9, on, theme)
            right -= 48
        end
        local trashed = false
        if not row.fixed then
            local on_trash, clicked = p:hit(right - 22, mid - 13, 26, 26)
            trashed = clicked
            if over then p:icon(right - 16, mid - 8, "trash-2", { size = 16, color = on_trash and theme.error or theme.muted }) end
            right -= 32
        end
        if row.state then
            local text = D.fit(p, row.state, math.max(170, w * 0.3), { size = 12 })
            p:text(right, mid - 8, text, { size = 12, color = row.state_color or theme.muted, align = "right" })
            right -= p:measure(text, { size = 12 }) + 14
        end

        local font = { size = 14, font = "semibold" }
        local extra = row.extra or ""
        local extra_w = extra ~= "" and p:measure(extra, { size = 12 }) + 12 or 0
        local title = D.fit(p, row.title, math.max(0, right - 86 - extra_w), font)
        p:text(86, 8, title, { size = 14, font = "semibold", color = on and theme.text or theme.muted })
        if extra_w > 0 then p:text(98 + p:measure(title, font), 10, extra, { size = 12, color = theme.accent }) end
        p:text(86, 29, D.fit(p, row.sub or "", math.max(0, right - 86), { size = 12 }), { size = 12, color = theme.muted })

        local _, clicked = p:hit(GRIP_W, 0, w - GRIP_W, h)
        if trashed then
            event = { kind = "remove", index = i }
        elseif toggled then
            event = { kind = "toggle", index = i, value = not on }
        elseif clicked and not drag then
            event = { kind = "open", key = row.key }
        end
    end)
    if not opts.body then return event end
    kit.reveal("row_open_" .. id .. row.key, is_open, function()
        core.imgui.push_id(id .. row.key)
        opts.body(i)
        core.imgui.pop_id()
        kit.space(8)
    end)
    return event
end

function R.draw(id, rows, opts)
    local down = core.input.is_key_down(LEFT_MOUSE) == true
    if not down then drag = nil end
    local event = nil
    for i, row in ipairs(rows) do event = draw_row(id, row, i, opts, down) or event end
    was_down[id] = down
    if event and event.kind == "move" then
        for i, row in ipairs(rows) do
            if row.key == drag.key then event.from = i end
        end
        if not event.from then return nil end
    end
    return event
end

function R.apply(event, list, open)
    if event.kind == "grab" then return nil, false end
    if event.kind == "open" then return open ~= event.key and event.key or nil, false end
    if event.kind == "move" then
        table.insert(list, event.to, table.remove(list, event.from))
    elseif event.kind == "toggle" then
        list[event.index].enabled = event.value
    elseif event.kind == "remove" then
        return open, true, table.remove(list, event.index)
    end
    return open, true
end

return R
