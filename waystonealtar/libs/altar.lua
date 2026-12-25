local Orbs = require("orbs")
local Art = require("art")

local FLY_MS, BURST_MS, FLASH_MS = 420, 700, 1100
local SPARKS = 18
local GOLD, BRIGHT = { 201, 164, 92, 255 }, { 255, 232, 176, 255 }
local GOOD, BAD = { 128, 214, 132, 255 }, { 232, 96, 80, 255 }
local TEXT, MUTED = { 232, 226, 214, 255 }, { 140, 132, 118, 255 }
local RARITY = { normal = { 205, 205, 205, 255 }, magic = { 136, 150, 255, 255 }, rare = { 255, 238, 120, 255 }, unique = { 214, 128, 66, 255 } }
local ORB_COLOR = {
    wisdom = { 190, 170, 130, 255 }, transmute = { 120, 160, 255, 255 }, aug = { 90, 200, 255, 255 }, alch = { 255, 205, 90, 255 }, regal = { 130, 180, 255, 255 }, exalt = { 255, 226, 158, 255 },
    chaos = { 255, 140, 70, 255 }, vaal = { 230, 50, 60, 255 },
}
local function alpha(c, a)
    return { c[1], c[2], c[3], math.floor(math.clamp(a, 0, 255)) }
end

local function ease(t)
    return 1 - (1 - t) ^ 3
end

local function fit(p, text, width, opts)
    if p:measure(text, opts) <= width then return text end
    local n = utf8.len(text) or 0
    while n > 1 do
        n -= 1
        local cut = text:sub(1, utf8.offset(text, n + 1) - 1) .. "…"
        if p:measure(cut, opts) <= width then return cut end
    end
    return ""
end

return function(Engine, Recipe)
    local Altar, side = {}, Recipe.side

    local function latest(key, kind)
        for i = #Engine.events, 1, -1 do
            local e = Engine.events[i]
            if e.key == key and e.kind == kind then return e, core.get_update_time() - e.at end
        end
        return nil
    end

    local function sockets(w)
        local out, left, right = {}, 0, 0
        for i, m in ipairs(w and w.mods or {}) do
            if m.suffix and right < side or left >= side then
                right += 1
                out[side + right] = { mod = m, order = i }
            else
                left += 1
                out[left] = { mod = m, order = i }
            end
        end
        return out
    end

    local function spot(i, cx, cy, r)
        local row = (i - 1) % side - (side - 1) / 2
        local a = i <= side and math.rad(180 - row * 38) or math.rad(row * 38)
        return cx + math.cos(a) * r, cy + math.sin(a) * r
    end

    local function draw_table(p, cx, cy, r, tone, time)
        p:circle(cx, cy, r * 1.5, { color = alpha(tone, 34), edge = alpha(tone, 0) })
        p:circle(cx, cy, r + 20, { border = alpha(GOLD, 50), border_width = 1 })
        p:circle(cx, cy, r - 22, { color = { 10, 9, 12, 190 }, border = alpha(GOLD, 70), border_width = 1 })
        for i = 0, 11 do
            local a = math.rad(i * 30) + time * 0.12
            local r0, r1 = r + 14, r + (i % 3 == 0 and 26 or 20)
            p:line(cx + math.cos(a) * r0, cy + math.sin(a) * r0, cx + math.cos(a) * r1, cy + math.sin(a) * r1, { color = alpha(GOLD, i % 3 == 0 and 170 or 80), thickness = 1.5 })
        end
    end

    local function draw_socket(p, x, y, slot, side, room, cfg, burst)
        local color = slot and (cfg.banned[slot.mod.stem] and BAD or Recipe.wanted(slot.mod.stem, cfg) and GOOD or GOLD) or MUTED
        local size = 13
        if slot then
            if burst then
                local f = 1 - burst
                p:circle(x, y, 13 + 26 * burst, { color = alpha(BRIGHT, 150 * f), edge = alpha(BRIGHT, 0) })
                size = 13 + 6 * f
            end
            p:circle(x, y, size + 8, { color = alpha(color, 90), edge = alpha(color, 0) })
            p:circle(x, y, size, { color = { 22, 18, 14, 255 }, border = color, border_width = 2 })
            p:circle(x, y, size * 0.5, { color = color })
            local opts = { size = 13, font = "semibold" }
            local tx = x + (side == "left" and -24 or 24)
            p:text(tx, y - 8, fit(p, slot.mod.label, room, opts), { size = 13, font = "semibold", align = side == "left" and "right" or "left", color = color == GOLD and TEXT or color, shadow = true })
        else
            p:circle(x, y, 10, { color = { 14, 13, 16, 255 }, border = alpha(MUTED, 110), border_width = 1 })
        end
    end

    local function draw_bars(p, w, x, y, width, cfg)
        local gap, count = 14, #Recipe.BONUSES
        local each = (width - gap * (count - 1)) / count
        for i, b in ipairs(Recipe.BONUSES) do
            local bx = x + (i - 1) * (each + gap)
            local value, min = w and w.bonus[b.key] or 0, cfg.want_bonus[b.key]
            local color = min and (value >= min and GOOD or BAD) or TEXT
            p:text(bx, y, "+" .. value .. " %", { size = 15, font = "semibold", color = color })
            p:text(bx, y + 20, fit(p, b.short, each, { size = 11 }), { size = 11, color = min and color or MUTED })
            p:bar(bx, y + 38, each, 4, math.min(1, value / b.top), { gradient = { alpha(GOLD, 255), BRIGHT }, track = alpha(MUTED, 50), rounding = 2 })
            if min then
                local lx = bx + each * math.min(1, min / b.top)
                p:line(lx, y + 34, lx, y + 46, { color = TEXT, thickness = 1.5 })
            end
        end
    end

    function Altar.draw(p, w, cfg)
        local width, height = p:size()
        local still = core.ui.theme().reduce_motion
        local time = still and 0 or p:time()
        local cx, cy = width / 2, (height - 62) / 2
        local r = math.min(132, (height - 130) / 2, width * 0.24)
        local tone = GOLD
        if w and w.status == "done" then tone = GOOD elseif w and w.status == "aside" then tone = BAD end

        draw_table(p, cx, cy, r, tone, time)
        local slots, goal = sockets(w), Recipe.goal(cfg.goal)
        local filled = w and #w.mods or 0
        p:ring(cx, cy, r, math.min(1, filled / goal.mods), { thickness = 4, color = tone, track = alpha(GOLD, 38) })
        if Engine.run and w and not still then
            local a = time * 2.4
            p:arc(cx, cy, r + 9, a, a + 0.9, { thickness = 2, color = alpha(BRIGHT, 200) })
            p:arc(cx, cy, r + 9, a + math.pi, a + math.pi + 0.9, { thickness = 2, color = alpha(BRIGHT, 200) })
        end

        local hit, hit_age = nil, nil
        if w and not still then hit, hit_age = latest(w.key, "orb") end
        local burst = hit and hit_age < BURST_MS and hit_age / BURST_MS or nil
        local room = cx - r - 40
        for i = 1, side * 2 do
            local x, y = spot(i, cx, cy, r)
            local slot = slots[i]
            local fresh = burst and slot and (hit.orb ~= "exalt" or slot.order > (hit.from or 0))
            draw_socket(p, x, y, slot, i <= side and "left" or "right", room, cfg, fresh and burst or nil)
        end

        if not w then
            p:text(cx, cy - 10, "No " .. Recipe.one, { size = 15, font = "semibold", align = "center", color = MUTED })
            draw_bars(p, nil, 16, height - 48, width - 32, cfg)
            return
        end

        local bob = still and 0 or math.sin(time * 1.6) * 3
        local pic = r * 0.95
        local rarity = RARITY[w.rarity] or RARITY.normal
        p:circle(cx, cy, pic * 0.62, { color = alpha(rarity, 60), edge = alpha(rarity, 0) })
        local path = Art.item(w.visual_id)
        if path then p:image(cx - pic / 2, cy - pic / 2 - 8 + bob, path, { width = pic, height = pic }) end
        p:text(cx, cy + pic * 0.36, w.title, { size = 17, font = "bold", align = "center", color = rarity, shadow = true })
        if w.corrupted then p:text(cx, cy + pic * 0.36 + 20, "Corrupted", { size = 12, font = "semibold", align = "center", color = BAD, shadow = true }) end

        if not still then
            local throw, age = latest(w.key, "throw")
            if throw and age < FLY_MS then
                local t = ease(age / FLY_MS)
                local color = ORB_COLOR[throw.orb]
                local x, y, size = cx, height - 60 + (cy - height + 60) * t, 46 - 14 * t
                p:line(x, y + 14, x, math.min(height - 56, y + 60), { color = alpha(color, 120), thickness = 5 })
                p:circle(x, y, size * 0.9, { color = alpha(color, 170), edge = alpha(color, 0) })
                local orb = Art.base(Orbs.ORB[throw.orb].id)
                if orb then p:image(x - size / 2, y - size / 2, orb, { width = size, height = size }) end
            end
            if burst then
                local color, f = ORB_COLOR[hit.orb], 1 - burst
                local reach = r * (0.2 + 1.15 * ease(burst))
                p:circle(cx, cy, reach, { border = alpha(color, 230 * f), border_width = 1 + 4 * f })
                p:circle(cx, cy, r * 0.7, { color = alpha(color, 150 * f * f), edge = alpha(color, 0) })
                for i = 1, SPARKS do
                    local a = i * 2.399 + (hit.at % 97)
                    local d = reach * (0.65 + 0.5 * ((i * 37 % 100) / 100))
                    p:circle(cx + math.cos(a) * d, cy + math.sin(a) * d + 26 * burst * burst, 0.8 + 2.2 * f, { color = alpha(BRIGHT, 255 * f) })
                end
            end
            local final, final_age = latest(w.key, w.status)
            if final and final_age < FLASH_MS then
                local t = final_age / FLASH_MS
                p:circle(cx, cy, r * (1 + 0.45 * ease(t)), { border = alpha(tone, 220 * (1 - t)), border_width = 3 })
            end
        end
        draw_bars(p, w, 16, height - 48, width - 32, cfg)
    end

    return Altar
end
