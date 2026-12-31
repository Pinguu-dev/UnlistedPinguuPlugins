local fit = require("fit")
local Skin = require("skin")

local kit = core.ui.kit
local GAP, ROW, HEAD, TILE_MIN = 6, 36, 26, 225

local alpha = Skin.alpha

local function mark(p, x, y, size, icon, color, on, th)
    local over, clicked = p:hit(x, y, size, size)
    p:rect(x, y, size, size, { color = alpha(color, on and 210 or over and 90 or 22), rounding = 6, border = alpha(color, on and 255 or over and 220 or 70), border_width = 1 })
    p:icon(x + 5, y + 5, icon, { size = size - 10, color = on and th.ink or alpha(color, over and 255 or 150) })
    return clicked
end

local function tile(p, x, y, w, title, below, want, never, can_ban, th)
    local color = want and th.success or never and th.error or th.muted
    p:rect(x, y, w, ROW, { color = want and alpha(color, 34) or never and alpha(color, 34) or alpha(th.raised, 130), rounding = 8, border = alpha(color, (want or never) and 200 or 45), border_width = 1 })
    local size = 24
    local by = y + (ROW - size) / 2
    local right = x + w - size - 6
    local ban = can_ban and mark(p, right, by, size, "x", th.error, never, th)
    if can_ban then right -= size + 4 end
    local need = mark(p, right, by, size, "check", th.success, want, th)
    local room = right - x - 14
    local name = { size = 13, font = "medium" }
    p:text(x + 8, y + (below and 4 or 10), fit(p, title, room, name), { size = 13, font = "medium", color = th.text })
    if below then p:text(x + 8, y + 20, fit(p, below, room, { size = 11 }), { size = 11, color = th.muted }) end
    return need, ban
end

local function level_tile(p, x, y, w, title, level, th)
    local on = level > 0
    p:rect(x, y, w, ROW, { color = alpha(on and th.accent or th.raised, on and 30 or 130), rounding = 8, border = alpha(on and th.accent or th.muted, on and 170 or 45), border_width = 1 })
    local size, picked = 24, nil
    local left = x + w - 3 * (size + 4) - 4
    for i = 1, 3 do
        local bx, by = left + (i - 1) * (size + 4), y + (ROW - size) / 2
        local over, clicked = p:hit(bx, by, size, size)
        local lit = i <= level
        p:rect(bx, by, size, size, { color = alpha(th.accent, lit and 210 or over and 90 or 22), rounding = 6, border = alpha(th.accent, lit and 255 or over and 220 or 70), border_width = 1 })
        p:text(bx + size / 2, by + 5, tostring(i), { size = 12, font = "semibold", align = "center", color = lit and th.ink or th.text2 })
        if clicked then picked = i == level and 0 or i end
    end
    p:text(x + 8, y + 10, fit(p, title, left - x - 14, { size = 13, font = "medium" }), { size = 13, font = "medium", color = th.text })
    return picked
end

return function(Recipe)
    local Board = {}

    function Board.draw(cfg, save, busy)
        local th = Skin.theme()
        local width = kit.width() or 640
        local cols = math.max(1, math.floor((width + GAP) / (TILE_MIN + GAP)))
        local w = (width - GAP * (cols - 1)) / cols
        local sections, height = {}, 0
        local function add(title, list, bonus)
            if #list == 0 then return end
            sections[#sections + 1] = { title = title, list = list, bonus = bonus, y = height }
            height += HEAD + math.ceil(#list / cols) * (ROW + GAP) + 8
        end
        local levels = Recipe.scores and cfg.score.on and cfg.score.weights or nil
        add(levels and "How important is each bonus?  1 a little, 3 very" or "Bonuses", Recipe.BONUSES, true)
        for _, s in ipairs(Recipe.sections(cfg)) do add(s.title, s.mods, false) end
        local changed = false
        kit.canvas(width, height, function(p)
            for _, s in ipairs(sections) do
                p:text(0, s.y + 2, s.title, { size = 13, font = "semibold", color = th.text })
                for i, m in ipairs(s.list) do
                    local x, y = ((i - 1) % cols) * (w + GAP), s.y + HEAD + (i - 1) // cols * (ROW + GAP)
                    if s.bonus and levels then
                        local level = level_tile(p, x, y, w, m.label, levels[m.key] or 0, th)
                        if level and not busy then
                            levels[m.key] = level
                            changed = true
                        end
                    elseif s.bonus then
                        local min = cfg.want_bonus[m.key]
                        if tile(p, x, y, w, m.label, nil, min ~= nil, false, false, th) and not busy then
                            if min then cfg.want_bonus[m.key] = nil else cfg.want_bonus[m.key] = 1 end
                            changed = true
                        end
                    else
                        local stem = m[1]
                        local want, never = cfg.want_mods[stem] == true, cfg.banned[stem] == true
                        local need, ban = tile(p, x, y, w, m[2], Recipe.below(m), want, never, true, th)
                        if (need or ban) and not busy then
                            cfg.want_mods[stem] = need and not want or nil
                            cfg.banned[stem] = ban and not never or nil
                            changed = true
                        end
                    end
                end
            end
        end)
        if changed then save() end
    end

    return Board
end
