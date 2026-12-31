local Orbs = require("orbs")
local Art = require("art")
local Skin = require("skin")
local fit = require("fit")

local alpha, mood_of = Skin.alpha, Skin.mood
local MAIN, SECOND, LIGHT, BLOOD, FLESH, NIGHT, DARK, PLATE, EDGE, CYAN, WHITE = Skin.MAIN, Skin.SECOND, Skin.LIGHT, Skin.BLOOD, Skin.FLESH, Skin.NIGHT, Skin.DARK, Skin.PLATE, Skin.EDGE, Skin.CYAN, Skin.WHITE
local TEXT, MUTED, GOOD, BAD, INK = Skin.TEXT, Skin.MUTED, Skin.GOOD, Skin.BAD, Skin.INK

local FOOT, LOW = 66, 92
local WIDE = 760
local SLOTS, BLOCKS, BARS, WARP, RAYS, CONFETTI = 8, 12, 44, 20, 16, 34
local WAVE_MS, WAVE_GAP_MS, WAVES, COMBO_MS, PARTY_MS, SHAKE_MS = 620, 90, 5, 1600, 2600, 320
local HOLD_MS, STALE_MS = 350, 1200
local BEAM_MS, BURST_MS, FLY_MS, FLOAT_MS, JACKPOT_MS, COUNT_MS, CRACK_MS = 320, 520, 520, 1100, 1700, 900, 420
local JACKPOT = 130
local TAU = math.pi * 2
local CRACKS = { { 0.3, 0.9, 0.55 }, { 1.5, 2.0, 1.55 }, { 2.7, 3.3, 2.9 }, { 4.0, 4.4, 4.15 }, { 5.2, 5.7, 5.3 } }
local BIG = { size = 13, font = "semibold" }

local function ease(t)
    return 1 - (1 - t) ^ 3
end

local function duration(ms)
    local s = math.floor(ms / 1000 + 0.5)
    return s < 60 and s .. " s" or string.format("%d:%02d min", s // 60, s % 60)
end

return function(Engine, Recipe)
    local Stage = {}
    local slots, flyers, floats = {}, {}, {}
    local seen, mood, last_at = 0, 0, 0
    local vaal, jackpot = nil, nil
    local pulse = { good = -math.huge, bad = -math.huge }
    local waves = {}
    local heat, spin, drift, beat = 0, 0, 0, 0
    local combo, combo_at, shake_at, shake_by = 0, -math.huge, -math.huge, 0
    local side = Recipe.side
    local wrapped, wrapped_of = nil, nil

    local function lines_of(p, text, width)
        local key = text .. "|" .. math.floor(width)
        if key == wrapped_of then return wrapped end
        local out, line = {}, ""
        for word in text:gmatch("%S+") do
            local longer = line == "" and word or line .. " " .. word
            if line ~= "" and p:measure(longer, BIG) > width then
                out[#out + 1] = line
                line = word
            else
                line = longer
            end
        end
        out[#out + 1] = line
        wrapped, wrapped_of = out, key
        return out
    end

    local function layout(p, compact)
        local width, height = p:size()
        local wide = not compact and width >= WIDE
        local L = { w = width, h = height, wide = wide, cx = width / 2, cy = (height - FOOT - LOW) / 2 + 6 }
        L.r = math.min((height - FOOT - LOW) / 2 - 34, width * (wide and 0.2 or 0.19))
        L.glow = L.cy - 4
        L.pile_x, L.pile_y = 120, L.cy + 6
        L.gate_x, L.good_y, L.bad_y = width - 120, L.cy - 88, L.cy + 84
        return L
    end

    local function slot_spot(L, i)
        local a = (i - 1) / SLOTS * TAU - math.pi / 2 + spin
        return L.cx + math.cos(a) * L.r, L.cy + math.sin(a) * L.r
    end

    local function gate_spot(L, good)
        if L.wide then return L.gate_x, good and L.good_y or L.bad_y end
        return good and L.w + 30 or -30, L.cy
    end

    local function shake(now, by)
        if now - shake_at > SHAKE_MS or by > shake_by then shake_at, shake_by = now, by end
    end

    local function wave(now, color, big)
        local last = waves[#waves]
        if not big and last and now - last.at < WAVE_GAP_MS then return end
        if #waves >= WAVES then table.remove(waves, 1) end
        waves[#waves + 1] = { at = now, color = color, big = big }
    end

    local function flying(key)
        for _, sent in ipairs(Engine.run and Engine.run.flights or {}) do
            if sent.key == key then return true end
        end
        return false
    end

    local function slot_of(key)
        for i = 1, SLOTS do
            if slots[i] and slots[i].key == key then return i end
        end
        return nil
    end

    local function take_slot(e, now)
        local at = slot_of(e.key)
        if not at then
            local oldest = math.huge
            for i = 1, SLOTS do
                local s = slots[i]
                if not s then
                    at = i
                    break
                end
                if now - s.at > HOLD_MS and s.at < oldest and not flying(s.key) then at, oldest = i, s.at end
            end
            if not at then return end
            slots[at] = { key = e.key, born = now }
        end
        local s = slots[at]
        s.item, s.orb, s.at, s.beam, s.hit = e.item, e.orb, now, now, nil
    end

    local function leave(e, L, now)
        local at, good = slot_of(e.key), e.kind == "done"
        local x, y = L.cx, L.cy
        if at then
            x, y = slot_spot(L, at)
            slots[at] = nil
        end
        local tx, ty = gate_spot(L, good)
        if #flyers < 24 then flyers[#flyers + 1] = { x = x, y = y, tx = tx, ty = ty, at = now, item = e.item, good = good } end
        local points = e.item.points
        if points and #floats < 12 then floats[#floats + 1] = { x = x, y = y - 34, at = now, text = tostring(points), good = good } end
        pulse[good and "good" or "bad"] = now + FLY_MS
        combo = good and combo + 1 or 0
        if good then combo_at = now end
        local rating = good and Recipe.rating and Recipe.rating(e.item, L.cfg)
        if rating and rating >= JACKPOT and (not jackpot or now - jackpot.at > JACKPOT_MS or rating > jackpot.rating) then
            jackpot = { at = now, item = e.item, rating = rating }
            wave(now, WHITE, true)
            shake(now, 9)
        end
    end

    local function sync(L, now, still)
        for _, e in ipairs(Engine.events) do
            if e.n > seen then
                seen = e.n
                if not still and now - e.at < 1500 then
                    if e.kind == "throw" then
                        if e.orb == "vaal" then vaal = { item = e.item, at = now } else take_slot(e, now) end
                    elseif e.kind == "orb" then
                        heat = math.min(1, heat + 0.12)
                        wave(now, Skin.ORB[e.orb] or MAIN, e.orb == "vaal")
                        if e.orb == "vaal" then
                            shake(now, 5)
                            vaal = { item = e.item, at = vaal and vaal.at or now, hit = now }
                        else
                            local at = slot_of(e.key)
                            if at then slots[at].item, slots[at].hit, slots[at].at = e.item, now, now end
                        end
                    elseif e.kind == "done" or e.kind == "aside" then
                        leave(e, L, now)
                    end
                end
            end
        end
        for i = 1, SLOTS do
            local s = slots[i]
            if s and (not Engine.run or now - s.at > STALE_MS and not flying(s.key)) then slots[i] = nil end
        end
        if vaal and (not Engine.run or now - math.max(vaal.at, vaal.hit or 0) > STALE_MS) then vaal = nil end
        for i = #flyers, 1, -1 do
            if now - flyers[i].at > FLY_MS then table.remove(flyers, i) end
        end
        for i = #floats, 1, -1 do
            if now - floats[i].at > FLOAT_MS then table.remove(floats, i) end
        end
        if jackpot and now - jackpot.at > JACKPOT_MS then jackpot = nil end
        local want, dt = vaal and 1 or 0, math.min(100, now - last_at)
        last_at = now
        mood = still and 0 or mood + math.clamp(want - mood, -dt / 350, dt / 160)
        if still then return end
        if not Engine.run then combo = 0 end
        heat = heat * math.exp(-dt / 900)
        local s = dt / 1000
        spin += s * (Engine.run and 0.25 + 0.9 * heat or 0)
        drift += s * (0.1 + 0.9 * heat + 0.5 * mood)
        beat += s * (Engine.run and 5 + 7 * heat or Engine.scan and 5 or 1.4)
        for i = #waves, 1, -1 do
            if now - waves[i].at > WAVE_MS then table.remove(waves, i) end
        end
    end

    local function draw_waves(p, L, now)
        for _, w in ipairs(waves) do
            local t = (now - w.at) / WAVE_MS
            local r = math.min(L.glow, L.r * (0.35 + (w.big and 1.5 or 0.85) * ease(t)))
            p:circle(L.cx, L.cy, r, { border = alpha(w.color, (w.big and 255 or 150) * (1 - t)), border_width = (w.big and 7 or 3) * (1 - t) + 0.5 })
        end
    end

    local function bolt(p, x0, y0, x1, y1, color, f, seed)
        local dx, dy = x1 - x0, y1 - y0
        local len = math.max(1, math.sqrt(dx * dx + dy * dy))
        local nx, ny, points = -dy / len, dx / len, { { x0, y0 } }
        for i = 1, 5 do
            local off = math.sin(seed * 12.9898 + i * 78.233) * 13
            points[i + 1] = { x0 + dx * i / 6 + nx * off, y0 + dy * i / 6 + ny * off }
        end
        points[7] = { x1, y1 }
        p:polyline(points, { color = alpha(color, 110 * f), thickness = 8 })
        p:polyline(points, { color = alpha(WHITE, 255 * f), thickness = 2 })
    end

    local function draw_ground(p, L, time)
        local tone = mood_of(MAIN, BLOOD, mood)
        p:glow(0, 0, L.w, L.h, { color = alpha(tone, 30 + 60 * heat + 60 * mood), size = 18, rounding = 16 })
        p:rect(0, 0, L.w, L.h, { gradient = { mood_of(DARK, Skin.WINE, mood), NIGHT }, vertical = true, rounding = 16, border = alpha(tone, 120 + 100 * heat), border_width = 1.5 })
        p:circle(L.cx, L.cy, L.glow, { color = alpha(tone, 50 + 50 * heat + 40 * mood), edge = alpha(tone, 0) })
        if time == 0 then return end
        local floor = L.h - FOOT - 4
        for i = 1, WARP do
            local t = (i * 0.618 + drift * (0.7 + 0.6 * (i % 4) / 4)) % 1
            local c, s = math.cos(i * 2.399), math.sin(i * 2.399)
            local d = L.r * 1.25 + t * t * L.w * 0.42
            local far = d + 6 + t * (16 + 90 * heat + 50 * mood)
            local x, y = L.cx + c * far, L.cy + s * far
            if x > 4 and x < L.w - 4 and y > 4 and y < floor then
                p:line(L.cx + c * d, L.cy + s * d, x, y, { color = alpha(mood_of(i % 2 == 0 and LIGHT or SECOND, FLESH, mood), (110 + 120 * heat) * math.sin(t * math.pi)), thickness = 1 + 1.5 * t })
            end
        end
    end

    local function draw_ring(p, L, share, time, busy)
        local tone, light = mood_of(MAIN, BLOOD, mood), mood_of(LIGHT, FLESH, mood)
        local r, k = L.r, L.r / 167
        p:circle(L.cx, L.cy, r, { border = alpha(tone, 70), border_width = 1.5 })
        local inner, power = r - 26 * k, (7 + 20 * heat + 8 * mood) * k
        for i = 0, BARS - 1 do
            local at = i / BARS
            local a = at * TAU - math.pi / 2
            local c, s = math.cos(a), math.sin(a)
            local swing = math.abs(math.sin(beat + i * 0.9) * math.sin(beat * 0.63 - i * 0.37))
            local len = 5 * k + power * swing
            local lit = at < share
            p:line(L.cx + c * inner, L.cy + s * inner, L.cx + c * (inner - len), L.cy + s * (inner - len), { color = lit and mood_of(mood_of(MAIN, SECOND, math.abs(at * 2 - 1)), BLOOD, mood) or alpha(EDGE, busy and 110 or 80), thickness = 3.5 * k })
        end
        p:ring(L.cx, L.cy, r + 32 * k, math.min(1, share), { thickness = 5, color = tone, track = alpha(EDGE, 45) })
        if share > 0.005 and share < 1 then
            local a = share * TAU - math.pi / 2
            local x, y = L.cx + math.cos(a) * (r + 32 * k), L.cy + math.sin(a) * (r + 32 * k)
            p:circle(x, y, 13, { color = alpha(light, 220), edge = alpha(tone, 0) })
            p:circle(x, y, 4, { color = WHITE })
        end
        if busy and time > 0 then
            local a = beat * 0.5
            for i = 0, 1 do
                p:arc(L.cx, L.cy, r, a + i * math.pi, a + i * math.pi + 0.9, { thickness = 3, color = light })
                p:arc(L.cx, L.cy, r, a + i * math.pi - 0.7, a + i * math.pi, { thickness = 2, color = alpha(tone, 150) })
            end
        end
    end

    local function draw_gate(p, L, good, gate, now, time, open)
        local x, y = gate_spot(L, good)
        local color, way = good and GOOD or BAD, good and 1 or -1
        local over, clicked = p:hit(x - 60, y - 50, 120, 122)
        local age = now - pulse[good and "good" or "bad"]
        local kick = age >= 0 and age < 300 and 1 - age / 300 or 0
        local r = 40 + 9 * kick
        p:circle(x, y, r + 36, { color = alpha(color, (gate.tab and 80 or 40) + 140 * kick), edge = alpha(color, 0) })
        if kick > 0 then p:circle(x, y, r + 40 * (1 - kick), { border = alpha(color, 255 * kick), border_width = 4 * kick }) end
        p:circle(x, y, r, { color = NIGHT, border = alpha(color, over and 255 or 200), border_width = 2 })
        for i = 0, 2 do
            local a = way * (time * 1.3 + beat * 0.2) + i * TAU / 3
            p:arc(x, y, r - 6, a, a + 1.2, { thickness = 3, color = alpha(color, gate.tab and 200 or 90) })
        end
        p:text(x, y - 15, tostring(gate.count), { size = 24 + 8 * kick, font = "bold", align = "center", color = TEXT, shadow = true })
        p:text(x, y + r + 10, gate.label, { size = 14, font = "semibold", align = "center", color = color })
        p:text(x, y + r + 28, fit(p, gate.tab and "to tab " .. gate.tab or "stay in the stash", 190, { size = 11 }), { size = 11, align = "center", color = MUTED })
        if clicked then open(4) end
    end

    local function draw_pile(p, L, time, open)
        local n, x, y = Engine.count.roll, L.pile_x, L.pile_y
        local over, clicked = p:hit(x - 70, y - 80, 140, 160)
        p:circle(x, y, 84, { color = alpha(MAIN, over and 60 or 30), edge = alpha(MAIN, 0) })
        local shown = math.min(6, #Engine.items)
        for i = shown, 1, -1 do
            local w = Engine.items[i]
            local path = Art.item(w.visual_id)
            local lift = i == 1 and math.sin(time * 1.6) * 2 or 0
            if path then p:image(x - 32 + (i % 2 * 2 - 1) * 5, y + 4 - (shown - i) * 11 + lift, path, { width = 64, height = 64, tint = alpha(TEXT, n > 0 and 255 or 120) }) end
        end
        p:text(x, y + 74, n > 0 and tostring(n) .. " to roll" or #Engine.items .. " " .. Recipe.many, { size = 14, font = "semibold", align = "center", color = TEXT })
        p:text(x, y + 93, "show the list", { size = 11, align = "center", color = over and MAIN or MUTED })
        if clicked then open(5) end
    end

    local function draw_slots(p, L, now)
        for i = 1, SLOTS do
            local s = slots[i]
            if s then
                local x, y = slot_spot(L, i)
                local color = Skin.ORB[s.orb] or MAIN
                local grow = ease(math.min(1, (now - s.born) / 180))
                local beam = now - s.beam
                if beam < BEAM_MS then bolt(p, L.cx + (x - L.cx) * 0.4, L.cy + (y - L.cy) * 0.4, x, y, color, 1 - beam / BEAM_MS, i + math.floor(now / 45)) end
                local punch = s.hit and math.max(0, 1 - (now - s.hit) / 160) or 0
                grow *= 1 + 0.28 * punch
                local r = 27 * grow
                p:circle(x, y, r + 18, { color = alpha(color, 130 + 120 * punch), edge = alpha(color, 0) })
                p:circle(x, y, r, { color = DARK, border = Skin.RARITY[s.item.rarity] or EDGE, border_width = 2 })
                local path = Art.item(s.item.visual_id)
                if path then p:image(x - 21 * grow, y - 21 * grow, path, { width = 42 * grow, height = 42 * grow }) end
                local share = math.min(1, #s.item.mods / (side * 2))
                if share > 0 then p:arc(x, y, r + 5, -math.pi / 2, share * TAU - math.pi / 2, { thickness = 3, color = LIGHT }) end
                if s.hit and now - s.hit < BURST_MS then
                    local t = (now - s.hit) / BURST_MS
                    p:circle(x, y, 27 + 34 * ease(t), { border = alpha(color, 255 * (1 - t)), border_width = 1 + 5 * (1 - t) })
                end
            end
        end
    end

    local function draw_vaal(p, L, now)
        local w, r = vaal.item, L.r - 34
        local beat = math.max(0, 1 - (now - vaal.at) / CRACK_MS)
        local path = Art.item(w.visual_id)
        local size = r * (1.1 + 0.25 * beat)
        local x, y = L.cx, L.cy
        local split = 3 + 13 * beat
        p:circle(x, y, r, { color = alpha(BLOOD, 130 + 120 * beat), edge = alpha(BLOOD, 0) })
        if path then
            p:image(x - size / 2 - split, y - size / 2, path, { width = size, height = size, tint = alpha(BLOOD, 150) })
            p:image(x - size / 2 + split, y - size / 2, path, { width = size, height = size, tint = alpha(CYAN, 130) })
            p:image(x - size / 2, y - size / 2, path, { width = size, height = size })
        end
        local reach = r * 0.62 * ease(math.min(1, (now - vaal.at) / 160))
        for _, c in ipairs(CRACKS) do
            p:polyline({
                { x + math.cos(c[1]) * 6, y + math.sin(c[1]) * 6 }, { x + math.cos(c[2]) * reach * 0.45, y + math.sin(c[2]) * reach * 0.45 },
                { x + math.cos(c[3]) * reach * 0.72, y + math.sin(c[3]) * reach * 0.72 }, { x + math.cos(c[1]) * reach, y + math.sin(c[1]) * reach },
            }, { color = alpha(FLESH, 140 + 115 * beat), thickness = 2 + 3 * beat })
        end
    end

    local function draw_progress(p, L, run, now)
        local n = run.done + run.aside
        local pop = math.max(0, 1 - (now - combo_at) / 180)
        local size = 48 + 14 * pop
        p:text(L.cx, L.cy - 14 - size * 0.55, tostring(n), { size = size, font = "bold", align = "center", color = pop > 0.4 and WHITE or TEXT, shadow = true })
        p:text(L.cx, L.cy + 16, "of " .. run.total, { size = 14, font = "medium", align = "center", color = MUTED })
        local age = now - combo_at
        if combo >= 3 and age < COMBO_MS then
            p:text(L.cx, L.cy + 36, "COMBO x" .. combo, { size = 15 + 7 * pop, font = "bold", align = "center", color = alpha(mood_of(CYAN, MAIN, math.min(1, combo / 12)), 255 * math.min(1, (COMBO_MS - age) / 400)), shadow = true })
        elseif run.best and run.best.rating then
            p:text(L.cx, L.cy + 38, "best " .. run.best.rating, { size = 12, font = "semibold", align = "center", color = MAIN })
        end
    end

    local function draw_stone(p, L, w, cfg, time)
        local size = L.r * 0.95
        local rarity = Skin.RARITY[w.rarity] or Skin.RARITY.normal
        p:circle(L.cx, L.cy, size * 0.64, { color = alpha(rarity, 60), edge = alpha(rarity, 0) })
        local path = Art.item(w.visual_id)
        if path then p:image(L.cx - size / 2, L.cy - size / 2 - 12 + math.sin(time * 1.6) * 3, path, { width = size, height = size }) end
        p:text(L.cx, L.cy + size * 0.34, w.title, { size = 17, font = "bold", align = "center", color = rarity, shadow = true })
        if w.corrupted then p:text(L.cx, L.cy + size * 0.34 + 21, "Corrupted", { size = 12, font = "semibold", align = "center", color = BAD, shadow = true }) end
        local left, right = 0, 0
        for _, m in ipairs(w.mods) do
            local on_right = m.suffix and right < side or left >= side
            local row = on_right and right or left
            if on_right then right += 1 else left += 1 end
            local a = math.rad((row - (side - 1) / 2) * 38)
            local way = on_right and 1 or -1
            local x, y = L.cx + math.cos(a) * L.r * way, L.cy + math.sin(a) * L.r
            local color = cfg.banned[m.stem] and BAD or Recipe.wanted(m.stem, cfg) and GOOD or MAIN
            p:circle(x, y, 24, { color = alpha(color, 110), edge = alpha(color, 0) })
            p:circle(x, y, 12, { color = NIGHT, border = color, border_width = 2 })
            p:circle(x, y, 6, { color = color })
            local rim = L.r + 32 * L.r / 167
            local tx = L.cx + way * (math.sqrt(math.max(0, rim * rim - (y - L.cy) ^ 2)) + 16)
            local room = on_right and (L.wide and L.gate_x - 100 or L.w - 10) - tx or tx - (L.wide and L.pile_x + 90 or 10)
            if room > 40 then p:text(tx, y - 8, fit(p, m.label, room, BIG), { size = 13, font = "semibold", align = on_right and "left" or "right", color = color == MAIN and TEXT or color, shadow = true }) end
        end
    end

    local function draw_bonuses(p, L, w, cfg)
        local count = #Recipe.BONUSES
        if count == 0 then return end
        local gap = 16
        local x0, y = 28, L.h - FOOT - LOW + 8
        local each = (L.w - 56 - gap * (count - 1)) / count
        local scoring = Recipe.scores and cfg.score.on
        for i, b in ipairs(Recipe.BONUSES) do
            local x = x0 + (i - 1) * (each + gap)
            local value, min = w.bonus[b.key], not scoring and cfg.want_bonus[b.key] or nil
            local color = min and (value >= min and GOOD or BAD) or TEXT
            p:text(x, y, "+" .. value .. " %", { size = 15, font = "semibold", color = color })
            if L.wide then p:text(x + each, y + 3, fit(p, b.short, each - 62, { size = 11 }), { size = 11, align = "right", color = MUTED }) end
            p:bar(x, y + 25, each, 5, math.min(1, value / b.top), { gradient = { MAIN, SECOND }, track = alpha(EDGE, 50), rounding = 2 })
            if not L.wide then p:text(x, y + 34, fit(p, b.short, each, { size = 10 }), { size = 10, color = MUTED }) end
            if min then
                local lx = x + each * math.min(1, min / b.top)
                p:line(lx, y + 20, lx, y + 35, { color = TEXT, thickness = 1.5 })
            end
        end
    end

    local function draw_moving(p, now)
        for _, f in ipairs(flyers) do
            local t = (now - f.at) / FLY_MS
            local color, k = f.good and GOOD or BAD, t * t * (3 - 2 * t)
            local x, y = f.x + (f.tx - f.x) * k, f.y + (f.ty - f.y) * k - 70 * math.sin(t * math.pi)
            local size = 46 * (1 - 0.55 * t)
            for i = 1, 4 do
                local b = math.max(0, t - i * 0.05)
                local q = b * b * (3 - 2 * b)
                p:circle(f.x + (f.tx - f.x) * q, f.y + (f.ty - f.y) * q - 70 * math.sin(b * math.pi), size * (0.4 - i * 0.07), { color = alpha(color, 170 - i * 34) })
            end
            p:circle(x, y, size * 0.8, { color = alpha(color, 150), edge = alpha(color, 0) })
            local path = Art.item(f.item.visual_id)
            if path then p:image(x - size / 2, y - size / 2, path, { width = size, height = size }) end
        end
        for _, f in ipairs(floats) do
            local t = (now - f.at) / FLOAT_MS
            p:text(f.x, f.y - 44 * ease(t), f.text, { size = 18 + 14 * math.max(0, 1 - t * 5), font = "bold", align = "center", color = alpha(f.good and LIGHT or BAD, 255 * (1 - t * t)), shadow = true })
        end
    end

    local function draw_jackpot(p, L, now)
        local t = (now - jackpot.at) / JACKPOT_MS
        local f, reach = 1 - t, L.r * (0.7 + 1.5 * ease(t))
        local floor = L.h - FOOT - 6
        if t < 0.12 then p:rect(0, 0, L.w, L.h - FOOT, { color = alpha(WHITE, 150 * (1 - t / 0.12)), rounding = 16 }) end
        p:circle(L.cx, L.cy, math.min(reach, L.glow), { color = alpha(MAIN, 200 * f), edge = alpha(MAIN, 0) })
        for i = 1, RAYS do
            local a = i / RAYS * TAU + t * 0.5
            local c, s = math.cos(a), math.sin(a)
            local far = reach
            if s < 0 then far = math.min(far, (L.cy - 6) / -s) elseif s > 0 then far = math.min(far, (floor - L.cy) / s) end
            p:line(L.cx + c * L.r * 0.5, L.cy + s * L.r * 0.5, L.cx + c * far, L.cy + s * far, { color = alpha(i % 2 == 0 and LIGHT or CYAN, 220 * f), thickness = i % 2 == 0 and 7 * f or 3 })
        end
        for i = 1, CONFETTI do
            local a, d = i * 2.399, L.r * (0.5 + ease(t) * (0.9 + 1.5 * (i * 37 % 100) / 100))
            local x, y = L.cx + math.cos(a) * d * 1.4, L.cy + math.sin(a) * d + 190 * t * t
            if y > 8 and y < floor - 8 then p:rect(x, y, 5 + i % 3 * 2, 4 + 5 * math.abs(math.sin(t * 20 + i)), { color = alpha(i % 4 == 0 and CYAN or i % 4 == 1 and MAIN or i % 4 == 2 and LIGHT or Skin.ORB.alch, 255 * math.min(1, f * 2)) }) end
        end
        local pop = 1 + 0.35 * math.max(0, 1 - t * 6)
        local size = L.r * 0.8 * pop
        local path = Art.item(jackpot.item.visual_id)
        p:circle(L.cx, L.cy, L.r - 22, { color = alpha(NIGHT, 235 * math.min(1, f * 3)) })
        if path then p:image(L.cx - size / 2, L.cy - size / 2 - 22, path, { width = size, height = size, tint = alpha(TEXT, 255 * math.min(1, f * 3)) }) end
        p:text(L.cx, L.cy + L.r * 0.24, tostring(jackpot.rating), { size = 38 * pop, font = "bold", align = "center", color = alpha(WHITE, 255 * math.min(1, f * 3)), shadow = true })
        p:text(L.cx, L.cy + L.r * 0.24 + 44, "JACKPOT", { size = 16, font = "bold", align = "center", color = alpha(math.floor(t * 16) % 2 == 0 and CYAN or MAIN, 255 * math.min(1, f * 3)), shadow = true })
    end

    local function draw_actions(p, L, actions, time)
        local x, y = 24, L.h - FOOT + 12
        for _, a in ipairs(actions) do
            local small = a.label == ""
            local w = small and 42 or p:measure(a.label, { size = 15, font = "bold" }) + 58
            local over, clicked = p:hit(x, y, w, 42)
            local main, danger = a.kind == "primary", a.kind == "danger"
            local color = danger and BLOOD or MAIN
            if main or danger then
                p:glow(x, y, w, 42, { color = alpha(color, over and 170 or 80 + 30 * math.sin(time * 3)), size = over and 20 or 14, rounding = 10 })
                p:rect(x, y, w, 42, { gradient = danger and { BLOOD, { 160, 20, 70, 255 } } or { MAIN, SECOND }, rounding = 10, border = alpha(danger and FLESH or LIGHT, over and 255 or 150), border_width = 1 })
                local sweep = time * 0.45 % 1 * 2.2
                if time > 0 and sweep < 1 then
                    local sx = x + 12 + (w - 50) * sweep
                    p:polyline({ { sx + 12, y + 2 }, { sx + 26, y + 2 }, { sx + 14, y + 40 }, { sx, y + 40 } }, { fill = alpha(WHITE, 90 * math.sin(sweep * math.pi)), color = alpha(WHITE, 0), closed = true, thickness = 1 })
                end
            else
                p:rect(x, y, w, 42, { color = alpha(PLATE, over and 255 or 150), rounding = 10, border = alpha(EDGE, over and 220 or 110), border_width = 1 })
            end
            local ink = (main or danger) and WHITE or TEXT
            p:icon(x + 13, y + 13, a.icon, { size = 16, color = ink })
            if not small then p:text(x + 38, y + 12, a.label, { size = 15, font = "bold", color = ink }) end
            if clicked then a.run() end
            x += w + 10
        end
        return x
    end

    local function draw_orbs(p, L, from, to)
        local x, y = from + 8, L.h - FOOT + 12
        for _, o in ipairs(Orbs.LIST) do
            local have, need, spent = Engine.stock[o.key] or 0, Engine.need[o.key] or 0, Engine.spent[o.key] or 0
            if have > 0 and o.key ~= "wisdom" or need > 0 or spent > 0 then
                if x + 76 > to then break end
                local path = Art.base(o.id)
                if path then p:image(x, y + 5, path, { width = 32, height = 32 }) end
                p:text(x + 36, y + 4, tostring(have), { size = 13, font = "semibold", color = need > have and BAD or TEXT })
                p:text(x + 36, y + 22, spent > 0 and "-" .. spent or need > 0 and "needs " .. need or "", { size = 10, color = need > have and BAD or MUTED })
                x += 86
            end
        end
    end

    local function draw_foot(p, L, v, time)
        p:line(20, L.h - FOOT, L.w - 20, L.h - FOOT, { color = alpha(mood_of(MAIN, BLOOD, mood), 90), thickness = 1 })
        local x = draw_actions(p, L, v.actions, time)
        local right = L.w - 24
        if v.pace and L.wide then
            p:text(right, L.h - FOOT + 11, string.format("%.1f", v.pace), { size = 24, font = "bold", align = "right", color = mood_of(LIGHT, CYAN, heat) })
            p:text(right, L.h - FOOT + 40, "orbs per second", { size = 10, align = "right", color = MUTED })
            right -= 110
        end
        if L.wide then draw_orbs(p, L, x, right) end
    end

    local function draw_note(p, L, v)
        if not v.text then return end
        local color = v.tone == "error" and BAD or v.tone == "warning" and Skin.theme().warning or v.tone == "success" and GOOD or MUTED
        local list = lines_of(p, v.text, L.w - 60)
        local h = 19 * math.min(3, #list)
        local y = L.h - FOOT - h - 10
        if v.tone then p:rect(20, y - 6, L.w - 40, h + 12, { color = alpha(NIGHT, 235), rounding = 8, border = alpha(color, 150), border_width = 1 }) end
        for i = 1, math.min(3, #list) do p:text(L.cx, y + (i - 1) * 19, list[i], { size = 13, font = "semibold", align = "center", color = color == MUTED and TEXT or color, shadow = true }) end
    end

    local function draw_finale(p, L, last, v, now, still)
        local best, wide = last.best, L.w >= 520
        local w, h = math.min(620, L.w - 32), best and 312 or 220
        local x, y = L.cx - w / 2, math.max(14, (L.h - FOOT - h) / 2)
        local t = still and 1 or ease(math.min(1, (now - last.at) / COUNT_MS))
        p:rect(0, 0, L.w, L.h - FOOT, { color = alpha(NIGHT, 190 * t), rounding = 16 })
        local party = (now - last.at) / PARTY_MS
        if not still and best and party < 1 then
            local floor = L.h - FOOT - 14
            for i = 1, CONFETTI do
                local fall = party * (1.1 + 0.7 * (i % 5) / 5) - (i % 7) * 0.06
                if fall > 0 and fall < 1 then p:rect(L.w * (0.03 + 0.94 * (i * 0.381 % 1)) + 14 * math.sin(fall * 9 + i), 6 + (floor - 6) * fall, 7, 4 + 6 * math.abs(math.sin(fall * 22 + i)), { color = alpha(i % 4 == 0 and CYAN or i % 4 == 1 and MAIN or i % 4 == 2 and SECOND or GOOD, 255 * (1 - fall * fall)) }) end
            end
        end
        p:glow(x, y, w, h, { color = alpha(MAIN, 150 * t), size = 30, rounding = 16 })
        p:rect(x, y, w, h, { gradient = { PLATE, DARK }, vertical = true, rounding = 16, border = MAIN, border_width = 2 })
        p:rect(x + 20, y + 52, (w - 40) * t, 2, { gradient = { MAIN, SECOND } })
        p:text(L.cx, y + 16, last.kind == "success" and "ALL DONE" or "RUN ENDED", { size = 24, font = "bold", align = "center", color = WHITE, shadow = true })
        local top = y + 62
        if best then
            local bx = wide and x + 92 or L.cx
            p:circle(bx, top + 48, 62, { color = alpha(MAIN, 110), edge = alpha(MAIN, 0) })
            local path = Art.item(best.item.visual_id)
            if path then p:image(bx - 44, top + 2, path, { width = 88, height = 88 }) end
            if wide then
                p:text(x + 172, top, "Best " .. Recipe.one, { size = 12, color = MUTED })
                p:text(x + 172, top + 16, best.item.title, { size = 18, font = "bold", color = Skin.RARITY.rare })
                p:text(x + w - 24, top - 4, tostring(math.floor(best.rating * t + 0.5)), { size = 38, font = "bold", align = "right", color = LIGHT })
                p:text(x + w - 24, top + 40, "points", { size = 11, align = "right", color = MUTED })
                local each = (w - 172 - 24) / 5
                for i, b in ipairs(Recipe.BONUSES) do
                    p:text(x + 172 + (i - 1) * each, top + 60, "+" .. best.item.bonus[b.key] .. " %", { size = 14, font = "semibold", color = TEXT })
                    p:text(x + 172 + (i - 1) * each, top + 79, fit(p, b.short, each - 6, { size = 10 }), { size = 10, color = MUTED })
                end
            end
            top += 112
        end
        local all = last.done + last.aside
        local cells = {
            { math.floor(last.done * t + 0.5), "good", GOOD }, { math.floor(last.aside * t + 0.5), "misses", BAD }, { all > 0 and math.floor(last.done / all * 100 * t + 0.5) .. " %" or "-", "good rate", TEXT },
            { duration(last.ms), "time", TEXT }, { string.format("%.1f", last.orbs * 1000 / math.max(1, last.ms)), "orbs per second", TEXT },
        }
        local each = (w - 32) / #cells
        for i, c in ipairs(cells) do
            local cx = x + 16 + each * (i - 0.5)
            p:text(cx, top, tostring(c[1]), { size = wide and 22 or 16, font = "bold", align = "center", color = c[3] })
            p:text(cx, top + 28, fit(p, c[2], each - 4, { size = 11 }), { size = 11, align = "center", color = MUTED })
        end
        local list = lines_of(p, last.text, w - 60)
        for i = 1, math.min(3, #list) do p:text(L.cx, top + 54 + (i - 1) * 18, list[i], { size = 13, align = "center", color = last.kind == "error" and BAD or MUTED }) end
        local over, clicked = p:hit(x + w - 42, y + 10, 32, 32)
        p:icon(x + w - 34, y + 18, "x", { size = 16, color = over and LIGHT or MUTED })
        if clicked then v.dismiss() end
    end

    function Stage.draw(p, v)
        local L = layout(p, v.compact)
        L.cfg = v.cfg
        local still = Skin.theme().reduce_motion
        local now, time = core.get_update_time(), still and 0 or p:time()
        local run, scan, w = Engine.run, Engine.scan, v.item
        sync(L, now, still)
        local jolt = not still and now - shake_at < SHAKE_MS and shake_by * (1 - (now - shake_at) / SHAKE_MS) or 0
        L.cx += math.sin(now * 0.13) * jolt
        L.cy += math.cos(now * 0.17) * jolt * 0.7
        local share = run and (run.done + run.aside) / math.max(1, run.total) or w and math.min(1, #w.mods / Recipe.goal(v.cfg.goal).mods) or 0
        draw_ground(p, L, time)
        if L.wide then
            for _, good in ipairs({ true, false }) do
                local x, y = gate_spot(L, good)
                p:line(L.cx + L.r + 30, L.cy + (good and -30 or 30), x - 52, y, { color = alpha(good and GOOD or BAD, 50), thickness = 1.5 })
            end
            if #Engine.items > 0 then p:line(L.pile_x + 70, L.cy, L.cx - L.r - 44, L.cy, { color = alpha(MAIN, 50), thickness = 1.5 }) end
        end
        draw_waves(p, L, now)
        draw_ring(p, L, share, time, run ~= nil or scan ~= nil)
        if L.wide then
            if #Engine.items > 0 then draw_pile(p, L, time, v.open) end
            draw_gate(p, L, true, v.gates.good, now, time, v.open)
            draw_gate(p, L, false, v.gates.bad, now, time, v.open)
        end
        if run then
            if vaal then draw_vaal(p, L, now) else draw_progress(p, L, run, now) end
            draw_slots(p, L, now)
        elseif w and not scan then
            draw_stone(p, L, w, v.cfg, time)
            draw_bonuses(p, L, w, v.cfg)
            if w.points then
                p:text(28, 24, tostring(w.points), { size = 34, font = "bold", color = w.points >= v.cfg.score.min and GOOD or TEXT, shadow = true })
                p:text(28, 66, "points, good from " .. v.cfg.score.min, { size = 12, color = MUTED })
            end
        else
            p:icon(L.cx - 26, L.cy - 26, "map", { size = 52, color = alpha(MAIN, 150 + 80 * math.sin(time * 2)) })
        end
        draw_moving(p, now)
        if jackpot then draw_jackpot(p, L, now) end
        if v.last then draw_finale(p, L, v.last, v, now, still) else draw_note(p, L, v) end
        draw_foot(p, L, v, time)
    end

    function Stage.mini(p, run, pace)
        local width = p:size()
        local n, r = run.done + run.aside, 25
        local flight = run.flights[1]
        local tone = flight and flight.bag and BLOOD or MAIN
        local share = n / math.max(1, run.total)
        for i = 0, BLOCKS - 1 do
            local a = i * TAU / BLOCKS - math.pi / 2
            p:arc(30, 32, r, a + 0.06, a + TAU / BLOCKS - 0.06, { thickness = 6, color = share * BLOCKS > i and tone or PLATE })
        end
        p:text(30, 23, tostring(n), { size = 15, font = "bold", align = "center", color = TEXT })
        p:text(68, 6, fit(p, run.text, width - 70, BIG), { size = 13, font = "semibold", color = TEXT })
        p:text(68, 25, run.done .. " good,  " .. run.aside .. " misses,  " .. math.max(0, run.total - n) .. " left", { size = 11, color = MUTED })
        if pace then p:text(68, 42, string.format("%.1f orbs per second", pace), { size = 11, color = tone }) end
    end

    return Stage
end
