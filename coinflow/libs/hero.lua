local Market = require("market")
local Deal = require("deal")
local Dealer = require("dealer")
local Surface = require("surface")
local Pen = require("pen")
local Art = require("art")

local Hero = {}

local alpha, mix = Pen.alpha, Pen.mix
local LEFT, RIGHT, COIN_Y, RADIUS = 150, 630, 118, 60
local MID = (LEFT + RIGHT) / 2
local DOTS = 22
local MODES = { { "now", "Right now" }, { "first", "First in line" }, { "best", "Top price" } }
local NAMES = { "Divine", "Chaos", "Exalted" }
local SHIFT = 0x10
local GOLD = { 255, 206, 92, 255 }
local GRADES = { { -10, "Bad price" }, { -4, "Below usual" }, { 1, "Fair price" }, { 5, "Good price" }, { math.huge, "Very good price" } }
local BREAKS = { -25, -10, -4, 1, 5, 12 }
local PAD = { "7", "8", "9", "4", "5", "6", "1", "2", "3", "C", "0", "OK" }

local pad = nil
local pulse = { pay = 0, get = 0, id = {} }

local function curve(t)
    return LEFT + 74 + (RIGHT - LEFT - 148) * t, COIN_Y - 46 * math.sin(math.pi * t)
end

local function coin(pen, side, x, th, now)
    local id = Deal[side]
    local it = id and Market.items[id]
    local tone = side == "pay" and th.accent2 or th.accent
    local picked = Deal.slot == side
    if pulse.id[side] ~= id then pulse.id[side], pulse[side] = id, now end
    local pop = th.reduce_motion and 0 or math.max(0, 1 - (now - pulse[side]) / 350)
    local over, click = pen:hit(x - RADIUS, COIN_Y - RADIUS, RADIUS * 2, RADIUS * 2)
    pen:circle(x, COIN_Y, RADIUS * (1.55 + pop * 0.25), { color = alpha(tone, it and 44 + pop * 60 or 18), edge = alpha(tone, 0) })
    pen:circle(x, COIN_Y, RADIUS, { color = mix(th.raised, { 10, 14, 24 }, 0.3), edge = { 10, 13, 23, 255 } })
    pen:circle(x, COIN_Y, RADIUS, { border = alpha(tone, over and 255 or picked and 220 or 110), border_width = picked and 2.4 or 1.4 })
    local turn = th.reduce_motion and 0 or now / 2600 * (side == "pay" and -1 or 1)
    for i = 0, 2 do pen:arc(x, COIN_Y, RADIUS + 8, turn + i * 2.094, turn + i * 2.094 + 0.9, 1.6, alpha(tone, picked and 210 or 90)) end
    if it then
        local path = Art.base(id)
        local size = 82 + pop * 16
        if path then pen:image(x - size / 2, COIN_Y - size / 2, path, size) end
    else
        pen:icon(x - 15, COIN_Y - 15, "plus", 30, alpha(tone, over and 255 or 170))
    end
    if click then Deal.slot = side end
    pen:text(x, 14, side == "pay" and "You pay" or "You get", 14, alpha(tone, 255), "center", "semibold")
    pen:text(x, 194, it and pen:fit(it.name, 250, 17, "semibold") or "Choose below", 17, it and th.text or th.muted, "center", "semibold")
    if it then
        local held = Market.have(id)
        pen:text(x, 217, (held > 0 and "You have " .. Market.number(held) or "You have none") .. "  ·  " .. Market.money(it.chaos) .. " each", 12, th.text2, "center")
    end
end

local function near(pen, x)
    return (pen:hit(x - 124, 230, 248, 128))
end

local function amount(pen, side, x, th, now)
    if not Deal[side] then return end
    local n = Deal.shown(side)
    local tone = side == "pay" and th.accent2 or th.accent
    local y, w = 238, 236
    pen:rect(x - w / 2, y, w, 46, { color = { 9, 12, 21, 255 }, rounding = 13, border = alpha(tone, Deal.drive == side and 150 or 50), border_width = 1.2 })
    for _, b in ipairs({ { -w / 2 + 5, "minus", -1 }, { w / 2 - 41, "plus", 1 } }) do
        local bx = x + b[1]
        local over, click = pen:hit(bx, y + 5, 36, 36)
        if click or pen:repeats(bx, y + 5, 36, 36, now) then Deal.nudge(side, b[3] * (core.input.is_key_down(SHIFT) and 10 or 1)) end
        pen:rect(bx, y + 5, 36, 36, { color = alpha(over and tone or th.raised, over and 70 or 200), rounding = 10 })
        pen:icon(bx + 10, y + 15, b[2], 16, over and th.text or th.text2)
    end
    local over, click = pen:hit(x - w / 2 + 44, y, w - 88, 46)
    if click then pad = { side = side, text = "", x = x } end
    local spin = pen:scroll(x - w / 2, y, w, 46)
    if spin ~= 0 then Deal.nudge(side, (spin > 0 and 1 or -1) * (core.input.is_key_down(SHIFT) and 10 or 1)) end
    local typing = pad and pad.side == side and pad.text ~= "" and pad.text
    pen:text(x, y + 8, typing or n and string.format("%d", n) or "…", 25, over and tone or n and th.text or th.muted, "center", "bold")
    local held = Market.have(Deal[side])
    local list = side == "pay" and { { "1", 1 }, { "Half", math.max(1, held // 2) }, { "All", math.max(1, held) }, { "10", 10 } } or { { "10", 10 }, { "1", 1 }, { "Max" }, { "100", 100 } }
    local all = near(pen, x)
    for i, c in ipairs(list) do
        if (all or i == 2 or i == 3) and pen:chip(x - w / 2 + (i - 1) * 60, y + 53, 56, 24, c[1], { size = 12 }) then Deal.set(side, c[2] or Deal.most()) end
    end
end

local function coins(pen, side, x, th)
    local other = side == "pay" and "get" or "pay"
    if not Deal[other] or not Market.is_fiat(Deal[side]) and not near(pen, x) then return end
    local plain = not Market.is_fiat(Deal[other])
    local n = plain and (Deal.shown(other) or 1)
    local total = plain and Market.value(Deal[other], n)
    for i, f in ipairs(Market.FIAT) do
        local cx, y, w = x - 118 + (i - 1) * 80, 322, 76
        local on = Deal[side] == f
        local over, click = pen:hit(cx, y, w, 30)
        local tone = side == "pay" and th.accent2 or th.accent
        pen:rect(cx, y, w, 30, { color = on and alpha(tone, 42) or alpha(th.raised, over and 255 or 130), rounding = 9, border = alpha(on and tone or over and th.text2 or th.muted, on and 220 or 60), border_width = 1 })
        local path = Art.base(f)
        if path then pen:image(cx + 3, y + 3, path, 24) end
        local unit = Market.value(f, 1)
        local est = total and unit and total / unit
        pen:text(cx + 29, y + 8, est and pen:fit(Market.number(est), 45, 12, "medium") or pen:fit(NAMES[i], 45, 12, "medium"), 12, on and th.text or th.text2, nil, "medium")
        if click then Deal.coin(side, f) end
    end
end

local function stream(pen, th, now)
    local live = Deal.quote ~= nil
    local points = {}
    for i = 0, 18 do
        local x, y = curve(i / 18)
        points[#points + 1] = { x, y }
    end
    pen:poly(points, { color = alpha(live and th.accent or th.muted, live and 70 or 40), thickness = 1.5 })
    if not live then return end
    local clock = th.reduce_motion and 0.3 or now / (Deal.mode == "now" and 1700 or 3000)
    for i = 1, DOTS do
        local t = (clock + i / DOTS) % 1
        local x, y = curve(t)
        local sway = math.sin(i * 2.4 + t * 9) * 7 * math.sin(math.pi * t)
        pen:circle(x, y + sway, 1.4 + 1.6 * math.sin(math.pi * t), { color = alpha(mix(th.accent2, th.accent, t), 235 * math.sin(math.pi * t) + 20) })
    end
end

local function gauge(pen, th)
    if not Deal.pay or not Deal.get then return end
    local q = Deal.quote
    local edge = q and q.edge
    local x, y, w = MID - 100, 319, 200
    local step, at = (w + 4) / 5, nil
    if edge then
        at = 1
        while at < 5 and edge >= GRADES[at][1] do at += 1 end
    end
    local function tone(i)
        return i < 3 and mix(th.error, th.warning, (i - 1) / 2) or mix(th.warning, th.success, (i - 2) / 2)
    end
    for i = 1, 5 do pen:rect(x + (i - 1) * step, y, step - 4, 7, { color = alpha(at and tone(i) or th.muted, i == at and 255 or 60), rounding = 3.5 }) end
    pen:text(x, y + 13, "bad", 10.5, th.muted)
    pen:text(x + w, y + 13, "very good", 10.5, th.muted, "right")
    if not at then
        pen:text(MID, y - 23, q and "No usual price known" or "Price check", 13, th.muted, "center", "medium")
        return
    end
    local part = math.clamp((edge - BREAKS[at]) / (BREAKS[at + 1] - BREAKS[at]), 0, 1)
    local kx = x + (at - 1) * step + 4 + part * (step - 12)
    pen:circle(kx, y + 3.5, 7, { color = { 9, 12, 21, 255 } })
    pen:circle(kx, y + 3.5, 5, { color = th.text })
    local note = math.abs(edge) < 0.5 and "" or string.format("  %+.1f %%", edge)
    pen:text(MID, y - 23, GRADES[at][2] .. note, 13.5, mix(tone(at), th.text, 0.25), "center", "semibold")
end

local function rate_line(q)
    local a, b = Market.items[Deal.pay], Market.items[Deal.get]
    if q.get >= q.pay then return "1 " .. a.name .. " = " .. Market.number(q.get / q.pay) .. " " .. b.name end
    return "1 " .. b.name .. " = " .. Market.number(q.pay / q.get) .. " " .. a.name
end

local function centre(pen, th, now)
    if Deal.pay or Deal.get then
        local over, click = pen:hit(MID - 22, COIN_Y - 24, 44, 44)
        pen:circle(MID, COIN_Y - 2, 21, { color = over and mix(th.raised, th.accent, 0.35) or th.raised })
        pen:circle(MID, COIN_Y - 2, 21, { border = alpha(th.accent, over and 255 or 120), border_width = 1.4 })
        pen:icon(MID - 9, COIN_Y - 11, "refresh-cw", 18, over and th.text or th.text2)
        if click then Deal.swap() end
    end
    if Deal.quote then pen:text(MID, 14, pen:fit(rate_line(Deal.quote), 330, 13, "medium"), 13, th.text2, "center", "medium") end
    if not Deal.pay or not Deal.get then return end
    local best = Deal.quotes and Deal.quotes.best
    for i, m in ipairs(MODES) do
        local x, y, w, h = MID - 100, 152 + (i - 1) * 43, 200, 39
        local on = Deal.mode == m[1]
        local q = Deal.quotes and Deal.quotes[m[1]]
        local over, click = pen:hit(x, y, w, h)
        pen:rect(x, y, w, h, { color = on and alpha(th.accent, 40) or alpha(th.raised, over and 255 or 130), rounding = 11, border = alpha(on and th.accent or th.muted, on and 235 or over and 130 or 40), border_width = on and 1.4 or 1 })
        pen:text(x + 13, y + 5, m[2], 13, on and th.text or th.text2, nil, "semibold")
        local note = m[1] == "now" and "instant" or m[1] == "first" and "beats the others by 1 %" or "waits in the queue"
        if m[1] == "now" and q and q.get and q.now < 1 then note = q.now > 0 and string.format("%.0f %% at once", math.max(1, q.now * 100)) or "waits" end
        pen:text(x + 13, y + 21, note, 10.5, th.muted)
        if q and q.get then pen:text(x + w - 12, y + 11, Market.number(Deal.drive == "pay" and q.get or q.pay), 14, on and th.accent or th.text2, "right", "bold") end
        if click then Deal.choose(m[1]) end
    end
end

local function button(pen, th, now)
    local x, y, w, h = 14, 366, 752, 54
    local over, click = pen:hit(x, y, w, h)
    local busy = Dealer.busy()
    if busy then
        over = over and Dealer.stoppable()
        pen:rect(x, y, w, h, { color = { 9, 12, 21, 255 }, rounding = 16, border = alpha(over and th.error or th.accent, 190), border_width = 1.4 })
        local part = Dealer.total > 0 and (Dealer.done + 0.5) / Dealer.total or 0
        pen:rect(x + 4, y + 4, math.max(24, (w - 8) * math.min(1, part)), h - 8, { gradient = { alpha(th.accent2, 90), alpha(th.accent, 130) }, rounding = 13 })
        local label = Dealer.job and Dealer.job.kind == "probe" and "Comparing prices" or Dealer.job and Dealer.job.kind == "stash" and "Loading your stash" or "Working"
        pen:text(MID, y + 16, over and "Stop" or label .. (Dealer.total > 1 and "  " .. math.min(Dealer.done + 1, Dealer.total) .. " / " .. Dealer.total or ""), 18, th.text, "center", "bold")
        if click and over then Dealer.stop() end
        return
    end
    local q = Deal.quote
    local ready = q and not Deal.block
    if ready then
        local tone = Deal.warn and th.warning or th.accent
        local armed = Deal.warn and now - Deal.armed < 3500
        pen:glow(x, y, w, h, alpha(tone, over and 110 or 55), over and 20 or 12, 16)
        pen:rect(x, y, w, h, { gradient = { alpha(Deal.warn and tone or mix(th.accent2, th.accent, 0.25), armed and 255 or 235), alpha(tone, armed and 255 or 235) }, rounding = 16 })
        pen:rect(x + 2, y + 2, w - 4, h / 2 - 2, { color = { 255, 255, 255, over and 46 or 24 }, rounding = 14 })
        local label = "Trade " .. Market.number(q.pay) .. " " .. Market.items[Deal.pay].name .. " for " .. Market.number(q.get) .. " " .. Market.items[Deal.get].name
        if armed then label = "Click again: " .. label end
        pen:text(MID, y + 15, pen:fit(label, w - 60, 18, "bold"), 18, { 9, 14, 20, 255 }, "center", "bold")
    else
        pen:rect(x, y, w, h, { color = alpha(th.raised, over and 220 or 150), rounding = 16, border = alpha(th.muted, 60), border_width = 1 })
        pen:text(MID, y + 17, pen:fit(Deal.block or "Pick an item below to start", w - 60, 16, "medium"), 16, th.text2, "center", "medium")
    end
    if click then Deal.go(now) end
    if not q then return end
    local parts = {}
    parts[1] = q.now >= 1 and "Fills at once" or q.now > 0 and string.format("%.0f %% fills at once, the rest waits", math.max(1, q.now * 100)) or "Waits until someone takes it"
    parts[#parts + 1] = Market.number(q.fee) .. " gold fee"
    if Deal.drive == "pay" and Deal.amount > q.pay then parts[#parts + 1] = Market.number(Deal.amount - q.pay) .. " stay with you" end
    pen:text(MID, 427, Deal.warn or table.concat(parts, "   ·   "), 12.5, Deal.warn and th.warning or th.text2, "center", "medium")
end

local function keypad(pen, th)
    if not pad then
        Surface.popup(nil)
        return
    end
    Surface.popup(true)
    Surface.layer(true)
    local x, y, w, h = pad.x - 100, 290, 200, 206
    pen:glow(x, y, w, h, { 0, 0, 0, 190 }, 26, 16)
    pen:rect(x, y, w, h, { color = { 16, 21, 34, 255 }, rounding = 16, border = alpha(th.accent, 150), border_width = 1.2 })
    for i, c in ipairs(PAD) do
        local cx, cy = x + 10 + (i - 1) % 3 * 61, y + 10 + (i - 1) // 3 * 47
        local over, click = pen:hit(cx, cy, 57, 43)
        local ok = c == "OK"
        pen:rect(cx, cy, 57, 43, { color = ok and alpha(th.accent, over and 255 or 200) or alpha(th.raised, over and 255 or 160), rounding = 10 })
        pen:text(cx + 28.5, cy + 10, c, 18, ok and { 9, 14, 20, 255 } or th.text, "center", "semibold")
        if click and ok then
            pad = nil
            break
        elseif click then
            pad.text = c == "C" and "" or #pad.text < 6 and pad.text .. c or pad.text
            Deal.set(pad.side, tonumber(pad.text) or 1)
        end
    end
    Surface.layer(false)
    local k = pen.k
    if pad and pad.open and Surface.away(pen.x + x * k, pen.y + y * k, w * k, h * k) then pad = nil end
    if pad then pad.open = true end
end

Hero.keypad = keypad

function Hero.close()
    pad = nil
end

function Hero.draw(pen, th, now)
    pen:rect(0, 0, 780, 452, { gradient = { { 19, 26, 43, 255 }, { 12, 16, 28, 255 } }, vertical = true, rounding = 20, border = alpha(th.muted, 40), border_width = 1 })
    stream(pen, th, now)
    coin(pen, "pay", LEFT, th, now)
    coin(pen, "get", RIGHT, th, now)
    amount(pen, "pay", LEFT, th, now)
    amount(pen, "get", RIGHT, th, now)
    coins(pen, "pay", LEFT, th)
    coins(pen, "get", RIGHT, th)
    centre(pen, th, now)
    gauge(pen, th)
    button(pen, th, now)
end

Hero.GOLD = GOLD

return Hero
