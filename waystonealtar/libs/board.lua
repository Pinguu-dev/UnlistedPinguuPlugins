local kit = core.ui.kit
local GAP, ROW, HEAD, TILE_MIN = 6, 36, 26, 205

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local function fit(p, text, width, opts)
    if p:measure(text, opts) <= width then return text end
    local n = #text
    while n > 1 do
        n -= 1
        local cut = text:sub(1, n) .. "…"
        if p:measure(cut, opts) <= width then return cut end
    end
    return ""
end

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

return function(Recipe)
    local Board = {}

    function Board.draw(cfg, save, busy)
        local th = core.ui.theme()
        local width = kit.width() or 640
        local cols = math.max(1, math.floor((width + GAP) / (TILE_MIN + GAP)))
        local w = (width - GAP * (cols - 1)) / cols
        local sections, height = {}, 0
        local function add(title, list, bonus)
            if #list == 0 then return end
            sections[#sections + 1] = { title = title, list = list, bonus = bonus, y = height }
            height += HEAD + math.ceil(#list / cols) * (ROW + GAP) + 8
        end
        add("Bonuses", Recipe.BONUSES, true)
        for _, s in ipairs(Recipe.sections(cfg)) do add(s.title, s.mods, false) end
        local changed = false
        kit.canvas(width, height, function(p)
            for _, s in ipairs(sections) do
                p:text(0, s.y + 2, s.title, { size = 13, font = "semibold", color = th.text })
                for i, m in ipairs(s.list) do
                    local x, y = ((i - 1) % cols) * (w + GAP), s.y + HEAD + (i - 1) // cols * (ROW + GAP)
                    if s.bonus then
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
