local D = require("draw")
local W = require("bot.widgets")
local Store = require("bot.store")
local Pictures = require("bot.pictures")
local Bot = require("bot.init")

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
