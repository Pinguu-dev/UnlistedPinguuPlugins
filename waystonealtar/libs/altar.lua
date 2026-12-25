local Orbs = require("orbs")
local Art = require("art")
local fit = require("fit")
local Skin = require("skin")

local FLY_MS, BURST_MS, FLASH_MS, MOVE_MS = 420, 700, 1100, 520
local EMBERS, PORTAL, PORTAL_ROOM, WIDE, LABEL = 16, 30, 150, 620, 32
local SPARKS = 18
local STEEL, BRIGHT = { 142, 160, 194, 255 }, { 222, 232, 250, 255 }
local GOOD, BAD = { 128, 214, 132, 255 }, { 232, 96, 80, 255 }
local TEXT, MUTED = { 232, 236, 244, 255 }, { 130, 138, 156, 255 }
local RARITY = { normal = { 205, 205, 205, 255 }, magic = { 136, 150, 255, 255 }, rare = { 255, 238, 120, 255 }, unique = { 214, 128, 66, 255 } }
local ORB_COLOR = {
    wisdom = { 190, 170, 130, 255 }, transmute = { 120, 160, 255, 255 }, aug = { 90, 200, 255, 255 }, alch = { 255, 205, 90, 255 }, regal = { 130, 180, 255, 255 }, exalt = { 255, 226, 158, 255 },
    chaos = { 255, 140, 70, 255 }, vaal = { 230, 50, 60, 255 },
}
local alpha = Skin.alpha

local function ease(t)
    return 1 - (1 - t) ^ 3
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
        p:circle(cx, cy, r + 20, { border = alpha(STEEL, 50), border_width = 1 })
        p:circle(cx, cy, r - 22, { color = { 9, 12, 20, 190 }, border = alpha(STEEL, 70), border_width = 1 })
        for i = 0, 11 do
            local a = math.rad(i * 30) + time * 0.12
            local r0, r1 = r + 14, r + (i % 3 == 0 and 26 or 20)
            p:line(cx + math.cos(a) * r0, cy + math.sin(a) * r0, cx + math.cos(a) * r1, cy + math.sin(a) * r1, { color = alpha(STEEL, i % 3 == 0 and 170 or 80), thickness = 1.5 })
        end
    end

    local function draw_socket(p, x, y, slot, side, room, cfg, burst)
        local color = slot and (cfg.banned[slot.mod.stem] and BAD or Recipe.wanted(slot.mod.stem, cfg) and GOOD or STEEL) or MUTED
        local size = 13
        if slot then
            if burst then
                local f = 1 - burst
                p:circle(x, y, 13 + 26 * burst, { color = alpha(BRIGHT, 150 * f), edge = alpha(BRIGHT, 0) })
                size = 13 + 6 * f
            end
            p:circle(x, y, size + 8, { color = alpha(color, 90), edge = alpha(color, 0) })
            p:circle(x, y, size, { color = { 16, 21, 32, 255 }, border = color, border_width = 2 })
            p:circle(x, y, size * 0.5, { color = color })
            local opts = { size = 13, font = "semibold" }
            local tx = x + (side == "left" and -LABEL or LABEL)
            p:text(tx, y - 8, fit(p, slot.mod.label, room, opts), { size = 13, font = "semibold", align = side == "left" and "right" or "left", color = color == STEEL and TEXT or color, shadow = true })
        else
            p:circle(x, y, 10, { color = { 13, 17, 26, 255 }, border = alpha(MUTED, 110), border_width = 1 })
        end
    end

    local function draw_stage(p, width, height, cy, tone, time)
        p:rect(0, 0, width, height, { gradient = { { 22, 29, 44, 225 }, { 10, 13, 22, 225 } }, vertical = true, rounding = 14, border = alpha(STEEL, 60), border_width = 1 })
        p:circle(width / 2, cy, math.min(width / 2, 330), { color = alpha(tone, 26), edge = alpha(tone, 0) })
        for _, side_x in ipairs({ 14, width - 14 }) do
            local way = side_x < width / 2 and 1 or -1
            for _, y in ipairs(#Recipe.BONUSES > 0 and { 14 } or { 14, height - 14 }) do
                local down = y < height / 2 and 1 or -1
                p:line(side_x, y, side_x + 34 * way, y, { color = alpha(STEEL, 130), thickness = 1.5 })
                p:line(side_x, y, side_x, y + 34 * down, { color = alpha(STEEL, 130), thickness = 1.5 })
                p:circle(side_x, y, 3, { color = STEEL })
            end
        end
        for i = 1, EMBERS do
            local seed = i * 0.618 % 1
            local rise = (seed + time * (0.02 + 0.03 * (i % 5) / 5)) % 1
            local x = width * (0.12 + 0.76 * (i * 0.381 % 1)) + math.sin(time * 0.7 + i) * 12
            p:circle(x, height * (1 - rise), 1 + i % 3 * 0.6, { color = alpha(BRIGHT, 110 * math.sin(rise * math.pi)) })
        end
    end

    local function draw_portal(p, x, y, color, gate, time, cx, cy, r)
        local way = x < cx and -1 or 1
        local x0, y0, x1, y1 = cx + way * r * 0.72, cy + r * 0.86, x - way * (PORTAL + 8), y
        p:line(x0, y0, x1, y1, { color = alpha(color, gate.tab and 70 or 25), thickness = 1.5 })
        if gate.tab and time > 0 then
            for i = 0, 2 do
                local t = (time * 0.35 + i / 3) % 1
                p:circle(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, 2.2, { color = alpha(color, 230 * math.sin(t * math.pi)) })
            end
        end
        p:circle(x, y, PORTAL + 24, { color = alpha(color, gate.tab and 90 or 40), edge = alpha(color, 0) })
        p:circle(x, y, PORTAL, { color = { 8, 11, 18, 255 }, border = alpha(color, gate.tab and 230 or 100), border_width = 2 })
        if gate.tab then
            for i = 0, 2 do
                local a = -way * time * 1.6 + i * math.pi * 2 / 3
                p:arc(x, y, PORTAL - 5, a, a + 1.1, { thickness = 2, color = alpha(color, 170) })
                p:arc(x, y, PORTAL + 6, -a, 0.6 - a, { thickness = 1.5, color = alpha(color, 110) })
            end
        end
        p:text(x, y - 12, tostring(gate.count), { size = 20, font = "bold", align = "center", color = TEXT, shadow = true })
        p:text(x, y + PORTAL + 10, gate.label, { size = 13, font = "semibold", align = "center", color = color })
        p:text(x, y + PORTAL + 27, fit(p, gate.tab or "stay here", PORTAL_ROOM - 20, { size = 11 }), { size = 11, align = "center", color = gate.tab and TEXT or MUTED })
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
            p:bar(bx, y + 38, each, 4, math.min(1, value / b.top), { gradient = { core.ui.theme().accent, core.ui.theme().accent2 }, track = alpha(MUTED, 50), rounding = 2 })
            if min then
                local lx = bx + each * math.min(1, min / b.top)
                p:line(lx, y + 34, lx, y + 46, { color = TEXT, thickness = 1.5 })
            end
        end
    end

    function Altar.draw(p, w, cfg, gates)
        local width, height = p:size()
        local th = core.ui.theme()
        local still = th.reduce_motion
        GOOD, BAD = th.success, th.error
        local time = still and 0 or p:time()
        local foot = #Recipe.BONUSES > 0 and 66 or 10
        local cx, cy = width / 2, (height - foot) / 2
        local r = math.min(132, (height - foot - 76) / 2, width * 0.24)
        local wide = width >= WIDE
        local gate_x, gate_y = 84, height - foot - 86
        local tone = STEEL
        if w and w.status == "done" then tone = GOOD elseif w and w.status == "aside" then tone = BAD end

        draw_stage(p, width, height, cy, tone, time)
        if wide then
            draw_portal(p, gate_x, gate_y, BAD, gates.bad, time, cx, cy, r)
            draw_portal(p, width - gate_x, gate_y, GOOD, gates.good, time, cx, cy, r)
        end
        draw_table(p, cx, cy, r, tone, time)
        local slots, goal = sockets(w), Recipe.goal(cfg.goal)
        local filled = w and #w.mods or 0
        p:ring(cx, cy, r, math.min(1, filled / goal.mods), { thickness = 4, color = tone, track = alpha(STEEL, 38) })
        if Engine.run and w and not still then
            local a = time * 2.4
            p:arc(cx, cy, r + 9, a, a + 0.9, { thickness = 2, color = alpha(th.accent, 230) })
            p:arc(cx, cy, r + 9, a + math.pi, a + math.pi + 0.9, { thickness = 2, color = alpha(th.accent, 230) })
        end

        local hit, hit_age = nil, nil
        if w and not still then hit, hit_age = latest(w.key, "orb") end
        local burst = hit and hit_age < BURST_MS and hit_age / BURST_MS or nil
        for i = 1, side * 2 do
            local x, y = spot(i, cx, cy, r)
            local slot = slots[i]
            local fresh = burst and slot and (hit.orb ~= "exalt" or slot.order > (hit.from or 0))
            local room = cx - math.abs(x - cx) - LABEL - 16
            if wide and y > gate_y - PORTAL - 24 then room -= PORTAL_ROOM end
            draw_socket(p, x, y, slot, i <= side and "left" or "right", room, cfg, fresh and burst or nil)
        end

        if not w then
            p:text(cx, cy - 10, "No " .. Recipe.one, { size = 15, font = "semibold", align = "center", color = MUTED })
            draw_bars(p, nil, 28, height - 58, width - 56, cfg)
            return
        end

        local bob = still and 0 or math.sin(time * 1.6) * 3
        local pic = r * 0.95
        local rarity = RARITY[w.rarity] or RARITY.normal
        p:circle(cx, cy, pic * 0.62, { color = alpha(rarity, 60), edge = alpha(rarity, 0) })
        local path = Art.item(w.visual_id)
        local move = Engine.run and Engine.run.move
        local gone = move and move.item == w and move.step ~= "find" and not move.home and not move.back
        if path and not gone then p:image(cx - pic / 2, cy - pic / 2 - 8 + bob, path, { width = pic, height = pic }) end
        if path and gone and wide and not still then
            local _, age = latest(w.key, "move")
            if age and age < MOVE_MS then
                local t = age / MOVE_MS
                local gx = w.status == "done" and width - gate_x or gate_x
                local x, y = cx + (gx - cx) * t, cy + (gate_y - cy) * t - 60 * math.sin(t * math.pi)
                local size = pic * (1 - 0.75 * t)
                p:circle(x, y, size * 0.7, { color = alpha(tone, 120), edge = alpha(tone, 0) })
                p:image(x - size / 2, y - size / 2, path, { width = size, height = size })
            end
        end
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
        draw_bars(p, w, 28, height - 58, width - 56, cfg)
    end

    return Altar
end
