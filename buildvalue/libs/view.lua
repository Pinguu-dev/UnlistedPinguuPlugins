local Art = require("art")
local Appraiser = require("appraiser")
local Book = require("book")
local Coins = require("coins")
local Skin = require("skin")
local fit = require("fit")

local kit = core.ui.kit
local alpha, mood = Skin.alpha, Skin.mood

local HEIGHT, TOP, GAP = 712, 116, 12
local DOLL_W, PAD = 540, 16
local POP_MS, GLIDE = 900, 0.12
local ROWS_H = 208
local TIER = {
    same = { "Same stats", Skin.GOOD, "Others sell one just as good. This price is solid." },
    close = { "Very close", Skin.CYAN, "Nobody sells one this good. Slightly worse ones cost this much." },
    rough = { "Rough guess", Skin.WARNING, "Yours is far better than anything on sale. Expect more than this." },
}
local PLACE = {
    weapon1 = { 0, 0, 112, 196 }, offhand1 = { 396, 0, 112, 196 }, weapon2 = { 120, 0, 68, 104 }, offhand2 = { 320, 0, 68, 104 }, helm = { 196, 0, 116, 104 }, body = { 196, 112, 116, 148 },
    belt = { 196, 268, 116, 58 }, amulet = { 320, 112, 68, 68 }, ring1 = { 120, 188, 68, 68 }, ring2 = { 320, 188, 68, 68 }, gloves = { 0, 204, 112, 122 }, boots = { 396, 204, 112, 122 },
    flask1 = { 64, 336, 68, 70 }, flask2 = { 142, 336, 68, 70 }, charm1 = { 220, 336, 68, 70 }, charm2 = { 298, 336, 68, 70 }, charm3 = { 376, 336, 68, 70 },
}
local FIXED = { "weapon1", "weapon2", "helm", "offhand2", "offhand1", "amulet", "body", "ring1", "ring2", "gloves", "belt", "boots", "flask1", "flask2", "charm1", "charm2", "charm3" }
local EMPTY = { weapon1 = "sword", offhand1 = "shield", weapon2 = "sword", offhand2 = "shield", helm = "user", body = "shirt", flask1 = "flask-conical", flask2 = "flask-conical" }

local NOTE = { success = Skin.GOOD, error = Skin.BAD, warning = Skin.WARNING, info = Skin.MUTED }

local View = {}
local selected, offer_index = nil, 1
local shown_total, last_frame = 0, 0
local dark = {}

local GEM = { 72, 214, 190, 255 }

local function rarity_color(rarity)
    if rarity == "gem" then return GEM end
    return Skin.RARITY[rarity] or Skin.RARITY.normal
end

local function deep(color)
    local d = dark[color]
    if not d then
        d = mood(color, Skin.NIGHT, 0.75)
        dark[color] = d
    end
    return d
end

local function picture(p, it, x, y, w, h, tint)
    local path = Art.item(it.visual_id) or it.base_id and Art.base(it.base_id)
    if path then p:image(x, y, path, { width = w, height = h, tint = tint }) else p:icon(x + w / 2 - 12, y + h / 2 - 12, "gem", { size = 24, color = alpha(Skin.MUTED, 120) }) end
end

local function inside(row, w, h)
    local iw, ih = math.max(1, tonumber(row.w) or 1), math.max(1, tonumber(row.h) or 1)
    local k = math.min(w / iw, h / ih)
    return iw * k, ih * k
end

local function button(p, x, y, w, h, label, color, active, icon)
    local over, clicked = p:hit(x, y, w, h)
    over = over and active
    if over then p:glow(x, y, w, h, { color = alpha(color, 110), size = 14, rounding = 10 }) end
    p:rect(x, y, w, h, { gradient = { alpha(color, not active and 25 or over and 150 or 95), alpha(color, not active and 15 or over and 90 or 45) }, vertical = true, rounding = 10, border = alpha(color, active and 220 or 60), border_width = 1.5 })
    local size = h > 44 and 18 or 14
    local o = { size = size, font = "semibold" }
    local tw = p:measure(label, o)
    local start = x + (w - tw - size - 8) / 2
    p:icon(start, y + (h - size) / 2, icon, { size = size, color = active and Skin.WHITE or Skin.MUTED })
    p:text(start + size + 8, y + h / 2 - size * 0.62, label, { size = size, font = "semibold", color = active and Skin.WHITE or Skin.MUTED })
    return clicked and active
end

local function pill(p, right, y, text, color)
    local w = p:measure(text, { size = 12, font = "semibold" }) + 20
    p:rect(right - w, y, w, 22, { color = alpha(color, 45), rounding = 11, border = alpha(color, 200), border_width = 1 })
    p:text(right - w / 2, y + 3, text, { size = 12, font = "semibold", align = "center", color = color })
    return w
end

local function plate(p, x, y, w, h, tone, strength)
    p:rect(x, y, w, h, { gradient = { alpha(Skin.DARK, 235), alpha(Skin.NIGHT, 245) }, vertical = true, rounding = 16, border = alpha(tone, strength), border_width = 1.2 })
end

local function start_label(job)
    if job then return "Stop", Skin.BAD, "circle-x" end
    local n = #Book.todo
    if n == 0 then return "Check all again", Skin.MAIN, "refresh-cw" end
    if not Book.checked then return "Value my build", Skin.MAIN, "sparkles" end
    return n == 1 and "Value 1 new piece" or "Value " .. n .. " new pieces", Skin.MAIN, "sparkles"
end

local function header(p, w, time, job)
    local heat = job and 0.5 + 0.5 * math.sin(time * 4) or 0
    plate(p, 0, 0, w, TOP - GAP, Skin.MAIN, 120 + 100 * heat)
    p:rect(16, 2, 110, TOP - GAP - 4, { gradient = { alpha(Skin.MAIN, 0), alpha(Skin.MAIN, 50 + 30 * heat) } })
    p:rect(126, 2, 330, TOP - GAP - 4, { gradient = { alpha(Skin.MAIN, 50 + 30 * heat), alpha(Skin.MAIN, 0) } })
    p:text(24, 14, "YOUR BUILD IS WORTH", { size = 12, font = "semibold", color = Skin.LIGHT })
    local right = w - 24
    if Book.priced == 0 then
        p:text(24, 34, "???", { size = 44, font = "bold", color = alpha(Skin.WHITE, 120) })
    else
        local number, unit = Coins.split(shown_total)
        local at_least = Book.tiers.rough + Book.tiers.close > 0 or Book.missing > 0
        local x = 24
        if at_least then
            p:text(x, 50, "at least", { size = 14, color = Skin.MUTED })
            x += p:measure("at least", { size = 14 }) + 10
        end
        p:text(x, 28, number, { size = 50, font = "bold", color = Skin.WHITE, shadow = true })
        x += p:measure(number, { size = 50, font = "bold" }) + 10
        p:text(x, 50, unit, { size = 24, font = "semibold", color = Skin.MAIN })
        x += p:measure(unit, { size = 24, font = "semibold" }) + 34
        local last = Book.last()
        local bx, bw = math.max(x, 330), w - 24 - 250 - 30 - math.max(x, 330)
        local at = bx
        p:text(bx, 18, Book.priced .. " of " .. #Book.items .. " pieces priced", { size = 13, color = Skin.TEXT })
        if last and not job and math.abs(last.total - Book.total) > Book.total * 0.005 then
            local more = Book.total > last.total
            p:text(bx + bw, 18, (more and "+" or "-") .. Coins.text(math.abs(Book.total - last.total)) .. " since " .. os.date("%d %b", last.at), { size = 13, align = "right", color = more and Skin.GOOD or Skin.BAD })
        end
        p:rect(bx, 42, bw, 14, { color = alpha(Skin.PLATE, 160), rounding = 7 })
        for _, key in ipairs({ "same", "close", "rough" }) do
            local part = Book.tiers[key] / #Book.items * bw
            if part > 0 then p:rect(at, 42, part - 2, 14, { gradient = { TIER[key][2], alpha(TIER[key][2], 150) }, rounding = 5 }) end
            at += part
        end
        at = bx
        for _, key in ipairs({ "same", "close", "rough" }) do
            local text = Book.tiers[key] .. " " .. TIER[key][1]:lower()
            p:circle(at + 5, 76, 4, { color = TIER[key][2] })
            p:text(at + 15, 68, text, { size = 12, color = Skin.MUTED })
            at += p:measure(text, { size = 12 }) + 34
        end
        if Book.missing > 0 and at + 100 < bx + bw then p:text(at, 68, Book.missing .. " without offers", { size = 12, color = Skin.MUTED }) end
    end
    local label, color, icon = start_label(job)
    if button(p, right - 250, job and 14 or 20, 250, job and 42 or 56, label, color, job ~= nil or #Book.items > 0, icon) then
        if job then Appraiser.stop() else Book.start() end
    end
    local note = not job and Book.current_note()
    if note then p:text(right, 84, fit(p, note.text, 400, { size = 12 }), { size = 12, align = "right", color = NOTE[note.kind] }) end
    if job then
        local done = (job.done + (job.steps and 1 - 0.75 ^ job.steps or 0)) / job.total
        p:rect(right - 250, 66, 250, 6, { color = alpha(Skin.PLATE, 200), rounding = 3 })
        p:rect(right - 250, 66, math.max(6, 250 * done), 6, { gradient = { Skin.SECOND, Skin.MAIN }, rounding = 3 })
        p:text(right, 78, fit(p, job.text, 250, { size = 12 }), { size = 12, align = "right", color = Skin.MUTED })
    end
end

local function worth(price)
    return Coins.text(price.chaos) .. (price.tier ~= "same" and price.count > 0 and "+" or "")
end

local function price_tag(p, x, y, w, h, price)
    local text = price and (price.chaos and worth(price) or "no offer") or nil
    if not text then return end
    local size = w < 90 and 11 or 13
    local color = price.chaos and TIER[price.tier][2] or Skin.MUTED
    p:rect(x + 3, y + h - 21, w - 6, 18, { color = alpha(Skin.NIGHT, 225), rounding = 6 })
    p:rect(x + 8, y + h - 4, w - 16, 2, { color = alpha(color, 220), rounding = 1 })
    p:text(x + w / 2, y + h - 20, fit(p, text, w - 8, { size = size, font = "semibold" }), { size = size, font = "semibold", align = "center", color = price.chaos and Skin.WHITE or Skin.MUTED })
end

local function cell(p, key, it, x, y, w, h, time, now, job)
    if not it then
        p:rect(x, y, w, h, { color = alpha(Skin.DARK, 120), rounding = 10, border = alpha(Skin.EDGE, 35), border_width = 1 })
        local icon = EMPTY[key]
        if icon then p:icon(x + w / 2 - 10, y + h / 2 - 10, icon, { size = 20, color = alpha(Skin.EDGE, 60) }) end
        return
    end
    local price = Book.price(it)
    local color = rarity_color(it.rarity)
    local over, clicked = p:hit(x, y, w, h)
    local running = job ~= nil and job.queue[1] ~= nil and job.queue[1].sig == it.sig
    local chosen = selected == it.key
    local share = price and price.chaos and Book.total > 0 and price.chaos / Book.total or 0
    if chosen or running or share > 0.15 then
        p:glow(x, y, w, h, { color = alpha(chosen and Skin.WHITE or running and Skin.MAIN or color, chosen and 90 or running and 120 + 60 * math.sin(time * 6) or 50 + 100 * share), size = 14, rounding = 10 })
    end
    p:rect(x, y, w, h, { gradient = { alpha(deep(color), over and 255 or 220), alpha(Skin.NIGHT, 240) }, vertical = true, rounding = 10, border = chosen and Skin.WHITE or alpha(color, over and 230 or 120), border_width = chosen and 2 or 1.2 })
    local iw, ih = inside(it.row, w - 10, h - (price and 28 or 12))
    local lift = over and 1.05 or 1
    iw, ih = iw * lift, ih * lift
    picture(p, it, x + (w - iw) / 2, y + (h - (price and 18 or 0) - ih) / 2, iw, ih, job and not running and not price and alpha(Skin.WHITE, 110) or nil)
    price_tag(p, x, y, w, h, price)
    if running then
        local at = y + 4 + (h - 8) * (0.5 + 0.5 * math.sin(time * 3))
        p:rect(x + 3, at - 9, w - 6, 18, { gradient = { alpha(Skin.MAIN, 0), alpha(Skin.MAIN, 90) }, vertical = true })
        p:line(x + 3, at + 9, x + w - 3, at + 9, { color = Skin.LIGHT, thickness = 2 })
    end
    local pop = Book.popped[it.sig]
    if pop and now - pop < POP_MS then
        local t = (now - pop) / POP_MS
        local grow = 26 * t
        local tone = price and price.chaos and TIER[price.tier][2] or Skin.MUTED
        p:rect(x - grow, y - grow, w + grow * 2, h + grow * 2, { rounding = 10 + grow, border = alpha(tone, 230 * (1 - t)), border_width = 3 * (1 - t) + 0.5, color = alpha(tone, 50 * (1 - t)) })
        for i = 1, 8 do
            local a = i * math.pi / 4 + 0.4
            local r = (math.max(w, h) / 2) * (0.6 + t)
            p:circle(x + w / 2 + math.cos(a) * r, y + h / 2 + math.sin(a) * r, 3 * (1 - t) + 0.5, { color = alpha(tone, 255 * (1 - t)) })
        end
    end
    if clicked then
        selected = not chosen and it.key or nil
        offer_index = 1
    end
end

local function row_of(p, items, y, time, now, job)
    local n, inner = math.max(#items, 1), DOLL_W - PAD * 2
    local size = math.min(68, (inner - (n - 1) * 8) / n)
    local x = PAD + (inner - n * size - (n - 1) * 8) / 2
    for i, it in ipairs(items) do cell(p, it.key, it, x + (i - 1) * (size + 8), y, size, 70, time, now, job) end
end

local function doll(p, y0, time, now, job)
    plate(p, 0, y0, DOLL_W, HEIGHT - y0, Skin.MAIN, 90)
    p:circle(DOLL_W / 2, y0 + 178, 170, { color = alpha(Skin.SECOND, 40), edge = alpha(Skin.SECOND, 0) })
    local by_key, jewels, gems = {}, {}, {}
    for _, it in ipairs(Book.items) do
        by_key[it.key] = it
        if it.key:find("^jewel") then jewels[#jewels + 1] = it elseif it.key:find("^gem") then gems[#gems + 1] = it end
    end
    for _, key in ipairs(FIXED) do
        local r = PLACE[key]
        cell(p, key, by_key[key], PAD + r[1], y0 + PAD + r[2], r[3], r[4], time, now, job)
    end
    row_of(p, jewels, y0 + PAD + 414, time, now, job)
    row_of(p, gems, y0 + PAD + 492, time, now, job)
    if #jewels == 0 then
        p:text(DOLL_W / 2, y0 + PAD + 440, "No jewels in the passive tree", { size = 12, align = "center", color = alpha(Skin.MUTED, 150) })
    end
end

local function overview(p, x, y, w, h, job)
    plate(p, x, y, w, h, Skin.SECOND, 90)
    if not Book.checked and not job then
        local cx = x + w / 2
        p:circle(cx, y + 150, 120, { color = alpha(Skin.MAIN, 60), edge = alpha(Skin.MAIN, 0) })
        p:icon(cx - 36, y + 114, "gem", { size = 72, color = Skin.LIGHT })
        p:text(cx, y + 226, "What is all this worth?", { size = 26, font = "bold", align = "center", color = Skin.WHITE })
        local lines = { "Press the button and I look up every piece in the market.", "No exact copy on sale? Then I find the closest ones", "and show you what is different.", "This takes about five minutes. Nothing is bought." }
        for i, line in ipairs(lines) do p:text(cx, y + 264 + i * 22, line, { size = 14, align = "center", color = i == #lines and Skin.LIGHT or Skin.MUTED }) end
        return
    end
    p:text(x + 20, y + 16, "Where your money is", { size = 18, font = "semibold", color = Skin.TEXT })
    p:text(x + w - 20, y + 20, "Click a piece to compare", { size = 12, align = "right", color = Skin.MUTED })
    local n = math.min(10, #Book.ranked)
    local top = n > 0 and math.max(1e-6, Book.ranked[1].chaos) or 1
    for i = 1, n do
        local e = Book.ranked[i]
        local ry = y + 50 + (i - 1) * 53
        local over, clicked = p:hit(x + 12, ry, w - 24, 48)
        local color = rarity_color(e.item.rarity)
        p:rect(x + 12, ry, w - 24, 48, { color = alpha(Skin.PLATE, over and 150 or 60), rounding = 9 })
        p:rect(x + 12, ry, math.max(10, (w - 24) * e.chaos / top), 48, { gradient = { alpha(color, over and 90 or 65), alpha(color, 5) } })
        local iw, ih = inside(e.item.row, 40, 40)
        picture(p, e.item, x + 40 - iw / 2, ry + 24 - ih / 2, iw, ih)
        p:text(x + 74, ry + 6, fit(p, e.item.name, w - 250, { size = 15, font = "semibold" }), { size = 15, font = "semibold", color = color })
        p:text(x + 74, ry + 26, e.item.label, { size = 12, color = Skin.MUTED })
        p:text(x + w - 28, ry + 5, Coins.text(e.chaos), { size = 17, font = "bold", align = "right", color = Skin.WHITE })
        p:text(x + w - 28, ry + 27, string.format("%.0f %%", e.chaos / math.max(Book.total, 1e-6) * 100), { size = 12, align = "right", color = TIER[e.tier][2] })
        if clicked then selected, offer_index = e.item.key, 1 end
    end
end

local function number(v)
    v = math.abs(v)
    return v % 1 < 0.05 and string.format("%.0f", v) or string.format("%.1f", v)
end

local function offer_cards(p, x, y, w, price)
    local n = #price.offers
    local gap = 8
    local cw = (w - gap * 4) / 5
    for i = 1, n do
        local o = price.offers[i]
        local cx = x + (i - 1) * (cw + gap)
        local over, clicked = p:hit(cx, y, cw, 74)
        local on = i == offer_index
        local tone = o.alike >= 0.92 and Skin.GOOD or o.alike >= 0.8 and Skin.CYAN or Skin.WARNING
        Skin.tile(p, cx, y, cw, 74, on, over, 10)
        p:text(cx + cw / 2, y + 7, string.format("%.0f %%", math.floor(o.alike * 100)), { size = 19, font = "bold", align = "center", color = tone })
        p:text(cx + cw / 2, y + 31, Coins.text(o.chaos), { size = 13, font = "semibold", align = "center", color = Skin.WHITE })
        p:text(cx + cw / 2, y + 51, fit(p, o.base, cw - 10, { size = 11 }), { size = 11, align = "center", color = Skin.MUTED })
        if clicked then offer_index = i end
    end
end

local function comparison(p, x, y, w, o)
    p:text(x, y, "YOUR ITEM", { size = 11, font = "semibold", color = Skin.MUTED })
    p:text(x + w, y, "THIS OFFER HAS", { size = 11, font = "semibold", align = "right", color = Skin.MUTED })
    local step = math.min(30, ROWS_H / math.max(1, #o.rows))
    for i, r in ipairs(o.rows) do
        local ry = y + 20 + (i - 1) * step
        local color = not r.found and Skin.BAD or r.score >= 0.995 and Skin.GOOD or r.score >= 0.75 and Skin.CYAN or Skin.WARNING
        p:rect(x, ry, w, step - 4, { color = alpha(Skin.PLATE, 90), rounding = 6 })
        if r.score > 0 then p:rect(x, ry, w * r.score, step - 4, { gradient = { alpha(color, 15), alpha(color, 85) } }) end
        local ty = ry + (step - 4) / 2 - 9
        local text = r.found and (r.theirs and number(r.theirs) or "same") or "missing"
        p:text(x + 10, ty, fit(p, r.text, w - 100, { size = 13 }), { size = 13, color = r.found and Skin.TEXT or Skin.MUTED })
        p:text(x + w - 10, ty, text, { size = 14, font = "semibold", align = "right", color = color })
    end
    local ey = y + 24 + #o.rows * step
    if #o.extra > 0 then p:text(x, ey, fit(p, "It also has: " .. table.concat(o.extra, ", "), w, { size = 12 }), { size = 12, color = Skin.MUTED }) end
end

local function detail(p, x, y, w, h, it, job)
    local price = Book.price(it)
    local color = rarity_color(it.rarity)
    plate(p, x, y, w, h, color, 130)
    p:circle(x + 58, y + 54, 52, { color = alpha(color, 45), edge = alpha(color, 0) })
    local iw, ih = inside(it.row, 76, 76)
    picture(p, it, x + 58 - iw / 2, y + 52 - ih / 2, iw, ih)
    p:text(x + 112, y + 18, fit(p, it.name, w - 330, { size = 21, font = "bold" }), { size = 21, font = "bold", color = color })
    p:text(x + 112, y + 48, fit(p, it.name == it.base and it.label or it.label .. ", " .. it.base, w - 330, { size = 13 }), { size = 13, color = Skin.MUTED })
    local right = x + w - 20
    local inner_x, inner_w = x + 20, w - 40
    if price and price.chaos then
        p:text(right, y + 12, worth(price), { size = 30, font = "bold", align = "right", color = Skin.WHITE })
        pill(p, right, y + 54, TIER[price.tier][1], TIER[price.tier][2])
        p:text(x + 112, y + 68, fit(p, price.listed and "From the price list, " .. price.count .. " are on sale." or price.count == 0 and "From the price list, I could not compare a real offer." or TIER[price.tier][3], w - 260, { size = 12 }), { size = 12, color = Skin.TEXT })
        offer_index = math.clamp(offer_index, 1, math.max(1, #price.offers))
        local o = price.offers[offer_index]
        if o then
            offer_cards(p, inner_x, y + 106, inner_w, price)
            comparison(p, inner_x, y + 194, inner_w, o)
            p:text(inner_x, y + h - 88, fit(p, "Sold by " .. o.seller .. " for " .. number(o.amount) .. " " .. o.currency .. (o.corrupted and ", corrupted" or ""), inner_w, { size = 12 }), { size = 12, color = Skin.LIGHT })
        end
    else
        local cx = x + w / 2
        p:icon(cx - 28, y + 190, price and "search" or "sparkles", { size = 56, color = alpha(Skin.LIGHT, 150) })
        p:text(cx, y + 264, price and "No offers found" or "No price yet", { size = 20, font = "semibold", align = "center", color = Skin.TEXT })
        p:text(cx, y + 294, price and fit(p, price.what, inner_w, { size = 13 }) or "Let me look it up in the market.", { size = 13, align = "center", color = Skin.MUTED })
    end
    local bw = (inner_w - 24) / 3
    local by = y + h - 56
    if button(p, inner_x, by, bw, 40, "Back", Skin.EDGE, true, "chevron-left") then selected = nil end
    if button(p, inner_x + bw + 12, by, bw, 40, price and "Check again" or "Find price", Skin.MAIN, job == nil and not it.listed, "refresh-cw") then Book.start({ it }) end
    if button(p, inner_x + (bw + 12) * 2, by, bw, 40, "Show in market", Skin.SECOND, job == nil, "store") then Book.show(it) end
end

function View.draw()
    local th = Skin.theme()
    local now = core.get_update_time()
    local job = Appraiser.job
    local dt = math.min(0.1, (now - last_frame) / 1000)
    last_frame = now
    if th.reduce_motion or shown_total == 0 or math.abs(shown_total - Book.total) < Book.total * 0.001 then shown_total = Book.total else shown_total += (Book.total - shown_total) * (1 - math.exp(-dt / GLIDE)) end
    local item = nil
    for _, it in ipairs(Book.items) do
        if it.key == selected then item = it end
    end
    kit.canvas(nil, HEIGHT, function(p)
        local w = p:size()
        local time = th.reduce_motion and 0 or p:time()
        header(p, w, time, job)
        doll(p, TOP, time, th.reduce_motion and math.huge or now, job)
        local x = DOLL_W + GAP
        if item then detail(p, x, TOP, w - x, HEIGHT - TOP, item, job) else overview(p, x, TOP, w - x, HEIGHT - TOP, job) end
    end)
end

function View.select(key)
    selected, offer_index = key, 1
end

return View
