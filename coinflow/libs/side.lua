local Market = require("market")
local Deal = require("deal")
local Dealer = require("dealer")
local Pen = require("pen")
local Art = require("art")
local Surface = require("surface")

local Side = {}

local alpha = Pen.alpha
local WIDE = 336
local ASK_MS = 3000
local CHART, FITS = 202, 6
local ask = { id = nil, what = nil, at = -math.huge }

local function card(pen, y, h, th)
    pen:rect(0, y, WIDE, h, { gradient = { { 19, 26, 43, 255 }, { 12, 16, 28, 255 } }, vertical = true, rounding = 20, border = alpha(th.muted, 40), border_width = 1 })
end

local function ratio(v)
    return v >= 1 and Market.number(v) .. " : 1" or "1 : " .. Market.number(1 / v)
end

local function ladder(pen, list, y, step, tone, th, most)
    for i = 1, math.min(4, #list) do
        local e = list[i]
        local ry = y + (i - 1) * step
        pen:rect(14, ry, math.max(3, (WIDE - 28) * math.sqrt(e.stock / most)), 19, { color = alpha(tone, i == 1 and 80 or 38), rounding = 5 })
        pen:text(22, ry + 2, ratio(e.rate), 12, i == 1 and th.text or th.text2, nil, "semibold")
        pen:text(WIDE - 22, ry + 2, Market.number(e.stock), 12, i == 1 and th.text or th.text2, "right")
    end
end

local function market(pen, th)
    card(pen, 0, 296, th)
    pen:text(18, 13, "Market", 16, th.text, nil, "semibold")
    local book = Dealer.book(Deal.get, Deal.pay)
    local can = Deal.pay and Deal.get and Market.is_fiat(Deal.pay) ~= Market.is_fiat(Deal.get) or Deal.pay and Deal.get and Market.is_fiat(Deal.pay)
    if can and pen:chip(WIDE - 142, 10, 128, 26, "Find best deal", { icon = "sparkles", size = 12, off = Dealer.busy() }) then Deal.compare() end
    if not book then
        pen:text(WIDE / 2, 140, Deal.pay and Deal.get and (Dealer.stuck and "No answer from the exchange" or "Reading the market") or "Pick a pair to see the market", 13, th.muted, "center")
        return
    end
    local most = 1
    for _, l in ipairs({ book.offers, book.rivals }) do
        for i = 1, math.min(4, #l) do most = math.max(most, l[i].stock) end
    end
    pen:text(18, 46, "On offer for you", 12, th.accent, nil, "medium")
    pen:text(WIDE - 18, 46, "stock", 11, th.muted, "right")
    ladder(pen, book.offers, 65, 23, th.accent, th, most)
    if #book.offers == 0 then pen:text(WIDE / 2, 98, "Nobody offers this right now", 12, th.muted, "center") end
    pen:text(18, 168, "Waiting next to you", 12, th.accent2, nil, "medium")
    ladder(pen, book.rivals, 187, 23, th.accent2, th, most)
    if #book.rivals == 0 then pen:text(WIDE / 2, 220, "Nobody, you would be the only one", 12, th.muted, "center") end
end

local plot = {}

local function chart(pen, y, h, th)
    card(pen, y, h, th)
    if plot.pay ~= Deal.pay or plot.get ~= Deal.get or plot.rev ~= Market.rev then
        local main, coin = Deal.pay, Deal.get
        if Market.is_fiat(main) and (not Market.is_fiat(coin) or (Market.value(main, 1) or 0) < (Market.value(coin, 1) or 0)) then main, coin = coin, main end
        plot = { pay = Deal.pay, get = Deal.get, rev = Market.rev, main = main, coin = coin, list = Market.history(main, coin) }
    end
    local a, b, list = Market.items[plot.main], Market.items[plot.coin], plot.list
    pen:text(18, y + 13, "Last 7 days", 16, th.text, nil, "semibold")
    pen:text(18, y + 36, pen:fit(a.name .. " in " .. b.name, WIDE - 36, 12), 12, th.text2)
    if not list then
        pen:text(WIDE / 2, y + 104, "No price history for this pair", 13, th.muted, "center")
        return
    end
    local n = #list
    local change = (list[n] / list[1] - 1) * 100
    local tone = change >= 0 and th.success or th.error
    pen:text(WIDE - 18, y + 14, string.format("%+.0f %%", change), 15, tone, "right", "bold")
    local lo, hi = math.huge, -math.huge
    for _, v in ipairs(list) do lo, hi = math.min(lo, v), math.max(hi, v) end
    local x, w, top, tall = 18, WIDE - 36, y + 72, 78
    local span = hi - lo
    local line, area = {}, {}
    for i, v in ipairs(list) do
        line[i] = { x + (i - 1) / (n - 1) * w, top + (span > hi * 1e-4 and (hi - v) / span or 0.5) * tall }
        area[i] = line[i]
    end
    area[n + 1], area[n + 2] = { x + w, top + tall + 10 }, { x, top + tall + 10 }
    pen:poly(area, { fill = alpha(tone, 34), color = alpha(tone, 0), closed = true, concave = true })
    pen:poly(line, { color = alpha(tone, 235), thickness = 2.2 })
    local at = n
    if pen:hit(x - 8, top - 12, w + 16, tall + 30) then at = math.clamp(math.floor(((Surface.mx - pen.x) / pen.k - x) / w * (n - 1) + 1.5), 1, n) end
    local p = line[at]
    if at < n then pen:line(p[1], top - 4, p[1], top + tall + 10, 1, alpha(th.text2, 90)) end
    pen:circle(p[1], p[2], 4.5, { color = tone })
    pen:circle(p[1], p[2], 2, { color = th.text })
    pen:text(18, y + h - 24, at == n and "today" or n - at == 1 and "1 day ago" or n - at .. " days ago", 11.5, th.muted)
    pen:text(WIDE - 18, y + h - 25, ratio(list[at]), 13, th.text, "right", "semibold")
end

local function outbid(o)
    local m, r = o.market_ratio, o.ratio
    if o.status ~= "open" or type(m) ~= "table" or type(r) ~= "table" or not m.have or not m.want or m.have <= 0 or not r.have or r.have <= 0 then return false end
    return m.want / m.have < r.want / r.have * 0.999
end

local function confirm(o, what, now)
    if ask.id == o.id and ask.what == what and now - ask.at < ASK_MS then
        ask.id = nil
        return true
    end
    ask.id, ask.what, ask.at = o.id, what, now
    return false
end

local function order(pen, o, y, th, now)
    local have, want = o.have or {}, o.want or {}
    local sold = o.have_total > 0 and math.clamp(1 - o.unsold / o.have_total, 0, 1) or 0
    if o.status == "completed" then sold = 1 end
    local ready = o.can_collect_bought or o.can_collect_unsold
    local late = outbid(o)
    pen:rect(12, y, WIDE - 24, 48, { color = alpha(th.raised, 130), rounding = 11, border = alpha(ready and th.accent or th.muted, ready and 190 or 30), border_width = 1.1 })
    if sold > 0 then pen:rect(12, y, math.max(12, (WIDE - 24) * sold), 48, { color = alpha(th.accent, 26), rounding = 11 }) end
    local a, b = have.id and Art.base(have.id), want.id and Art.base(want.id)
    if a then pen:image(18, y + 9, a, 30) end
    pen:icon(50, y + 18, "chevron-right", 11, th.muted)
    if b then pen:image(62, y + 9, b, 30) end
    pen:text(99, y + 7, pen:fit(Market.number(o.have_total) .. " for " .. (o.want_total and Market.number(o.want_total) or "?"), 110, 13, "semibold"), 13, th.text, nil, "semibold")
    local state = o.status == "completed" and "finished" or o.status == "cancelled" and "cancelled" or late and "outbid" or string.format("%.0f %% done", sold * 100)
    local tone = o.status == "completed" and th.success or late and th.warning or th.text2
    local asking = ask.id == o.id and now - ask.at < ASK_MS
    pen:text(99, y + 26, asking and "Sure? No gold back" or state, 11.5, asking and th.warning or tone)
    local busy = Dealer.busy()
    if ready then
        if pen:chip(WIDE - 96, y + 11, 76, 26, "Collect", { on = true, off = busy }) then Dealer.push({ { kind = "collect", id = o.id } }) end
    elseif o.can_cancel then
        if pen:chip(WIDE - 122, y + 11, 66, 26, "Relist", { off = busy, size = 12, color = late and th.warning or nil, on = late or asking and ask.what == "relist" }) and confirm(o, "relist", now) then Deal.relist(o) end
        if pen:chip(WIDE - 50, y + 11, 30, 26, "", { icon = "x", off = busy, size = 12, color = th.error, on = asking and ask.what == "cancel" }) and confirm(o, "cancel", now) then Dealer.push({ { kind = "cancel", id = o.id, chain = o.id }, { kind = "collect", id = o.id, chain = o.id } }) end
    end
end

local function orders(pen, th, now)
    local y = 308
    local short = Deal.pay and Deal.get and #Dealer.orders <= FITS
    local h = short and 572 - CHART or 572
    card(pen, y, h, th)
    if short then chart(pen, y + h + 12, CHART - 12, th) end
    pen:text(18, y + 13, "Orders", 16, th.text, nil, "semibold")
    pen:text(78, y + 16, #Dealer.orders .. " / " .. Dealer.slots, 12.5, th.muted)
    local ready = 0
    for _, o in ipairs(Dealer.orders) do
        if o.can_collect_bought or o.can_collect_unsold then ready += 1 end
    end
    if ready > 0 and pen:chip(WIDE - 142, y + 10, 128, 26, "Collect all  " .. ready, { on = true, size = 12, off = Dealer.busy() }) then Deal.collect_all() end
    if #Dealer.orders == 0 then
        pen:icon(WIDE / 2 - 17, y + h / 2 - 34, "coins", 34, alpha(th.muted, 120))
        pen:text(WIDE / 2, y + h / 2 + 12, "No open orders", 13.5, th.muted, "center")
        return
    end
    for i = 1, math.min(10, #Dealer.orders) do order(pen, Dealer.orders[i], y + 46 + (i - 1) * 52, th, now) end
end

function Side.draw(pen, th, now)
    market(pen, th)
    orders(pen, th, now)
end

return Side
