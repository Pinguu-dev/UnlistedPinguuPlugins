local Market = require("market")
local Deal = require("deal")
local Dealer = require("dealer")
local Pen = require("pen")
local Art = require("art")
local Surface = require("surface")

local Picker = { tab = "mine", query = "" }

local alpha = Pen.alpha
local COLS, ROWS, TW, TH, GAP = 4, 4, 187, 72, 6
local GRID_Y, GRID_H = 68, 306
local BOX = 210
local TABS = { { "mine", "My items", "package" }, { "stars", "Favourites", "sparkles" }, { "again", "Again", "clock" }, { "popular", "Popular", "coins" }, { "rising", "Rising", "chevron-right" } }
local GOLD = { 255, 206, 92, 255 }

local scroll, glide, typing = 0, 0, false
local found, found_for, found_rev = {}, nil, -1

local function starts(low, part)
    if low:sub(1, #part) == part then return true end
    local at = low:find(part, 2, true)
    while at do
        if low:sub(at - 1, at - 1):find("[%s%(]") then return true end
        at = low:find(part, at + 1, true)
    end
    return false
end

local function matches(low, parts)
    for _, part in ipairs(parts) do
        if not starts(low, part) then return false end
    end
    return true
end

local function by_volume(a, b)
    if a.volume ~= b.volume then return a.volume > b.volume end
    return a.name < b.name
end

local function search()
    if found_for == Picker.query and found_rev == Market.rev then return end
    found_for, found_rev = Picker.query, Market.rev
    found = {}
    local q = Picker.query:lower():gsub("['’]", "")
    local parts = {}
    for part in q:gmatch("%S+") do parts[#parts + 1] = part end
    for _, it in ipairs(Market.list) do
        if matches(it.low, parts) then found[#found + 1] = it end
    end
    if #found == 0 then
        local whole = table.concat(parts, " ")
        for _, it in ipairs(Market.list) do
            if it.low:find(whole, 1, true) then found[#found + 1] = it end
        end
    end
    table.sort(found, by_volume)
end

local function refs(ids)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = Market.items[id] end
    return out
end

local function content()
    if Picker.query:find("%S") then return found, "item" end
    if Picker.tab == "mine" then return Market.mine, "mine" end
    if Picker.tab == "stars" then return refs(Deal.favourites), "item" end
    if Picker.tab == "again" then return Deal.again, "pair" end
    if Picker.tab == "popular" then return Market.popular, "item" end
    if Picker.tab == "rising" then return Market.rising, "rise" end
    local g = Market.groups[Picker.tab]
    return g and g.list or {}, "item"
end

local function open(tab)
    Picker.tab, Picker.query, scroll = tab, "", 0
end

local function box(pen, th, now)
    local x, w, h = 0, BOX, 34
    local px, py, k = pen.x + (x + 32) * pen.k, pen.y, pen.k
    local active, over = false, false
    if not Surface.covered() then
        local text
        text, active, over = Surface.field("search", px, py, (w - 62) * k, h * k, math.floor(14 * k), Picker.query)
        if text ~= Picker.query then Picker.query, scroll = text, 0 end
    end
    if typing and not active and core.imgui.is_key_pressed("enter", false) and Picker.query:find("%S") then
        search()
        if found[1] then Deal.pick(found[1].id) end
    end
    typing = active
    pen:rect(x, 0, w, h, { color = { 9, 12, 21, 255 }, rounding = 11, border = alpha((active or over) and th.accent or th.muted, active and 235 or over and 170 or 70), border_width = active and 1.5 or 1 })
    pen:icon(x + 10, 9.5, "search", 15, active and th.accent or th.text2)
    local word = Picker.query
    local limit = w - 68
    if word == "" and not active then
        pen:text(x + 32, 8, "Search items", 14, th.muted)
    else
        local from = 1
        while from < #word and pen:width(word:sub(from), 14, "medium") > limit do from = (utf8.offset(word, 2, from) or #word) end
        local shown = word:sub(from)
        pen:text(x + 32, 8, shown, 14, th.text, nil, "medium")
        if active and now % 1000 < 550 then
            local cx = x + 33 + (shown ~= "" and pen:width(shown, 14, "medium") or 0)
            pen:line(cx, 9, cx, 25, 1.4, th.accent)
        end
    end
    if word ~= "" and pen:chip(BOX - 28, 6, 22, 22, "", { icon = "x", size = 10 }) then Picker.query, scroll = "", 0 end
end

local function shelf(pen, x, w, on, th, label)
    local over, click = pen:hit(x, 0, w, 34)
    if on then
        pen:rect(x + 1, 0, w - 2, 34, { color = alpha(th.accent, 50), rounding = 10, border = alpha(th.accent, 235), border_width = 1.2 })
    elseif over then
        pen:rect(x + 1, 0, w - 2, 34, { color = alpha(th.raised, 255), rounding = 10 })
    end
    return over, click, over and label or nil
end

local function tabs(pen, th)
    local x, w = BOX + 10, 31
    local free = Picker.query == ""
    local tip, at
    for _, t in ipairs(TABS) do
        local on = free and Picker.tab == t[1]
        local over, click, label = shelf(pen, x, w, on, th, t[2])
        pen:icon(x + w / 2 - 8.5, 8.5, t[3], 17, on and th.accent or over and th.text or th.text2)
        if label then tip, at = label, x + w / 2 end
        if click then open(t[1]) end
        x += w
    end
    pen:line(x + 6, 7, x + 6, 27, 1, alpha(th.muted, 80))
    x += 12
    w = math.min(34, (780 - x) / math.max(1, #Market.groups))
    local size = math.min(25, w - 1)
    for i, g in ipairs(Market.groups) do
        local on = free and Picker.tab == i
        local over, click, label = shelf(pen, x, w, on, th, g.label)
        local path = g.face and Art.base(g.face.id)
        if path then
            pen:image(x + (w - size) / 2, 17 - size / 2, path, size, (on or over) and 255 or 165)
        else
            pen:text(x + w / 2, 8, g.label:sub(1, 1), 14, on and th.accent or th.text2, "center", "semibold")
        end
        if label then tip, at = label, x + w / 2 end
        if click then open(i) end
        x += w
    end
    return tip, at
end

local function heading(pen, th)
    local name = "Search"
    if not Picker.query:find("%S") then
        name = Market.groups[Picker.tab] and Market.groups[Picker.tab].label or name
        for _, t in ipairs(TABS) do
            if t[1] == Picker.tab then name = t[2] end
        end
    end
    local list = content()
    pen:text(2, 43, name, 14.5, th.text, nil, "semibold")
    pen:text(12 + pen:width(name, 14.5, "semibold"), 45, Market.number(#list), 12.5, th.muted, nil, "medium")
end

local function bubble(pen, text, x, th)
    local w = pen:width(text, 12.5, "medium") + 22
    x = math.clamp(x - w / 2, 0, 780 - w)
    pen:rect(x, 38, w, 25, { color = { 20, 27, 44, 255 }, rounding = 9, border = alpha(th.accent, 150), border_width = 1 })
    pen:text(x + w / 2, 43, text, 12.5, th.text, "center", "medium")
end

local function spark(pen, it, x, y, w, h, th)
    local s = it.spark
    if #s < 2 then return end
    local lo, hi = math.huge, -math.huge
    for _, v in ipairs(s) do lo, hi = math.min(lo, v), math.max(hi, v) end
    local span = math.max(hi - lo, 1e-6)
    local line = {}
    for i, v in ipairs(s) do line[i] = { x + (i - 1) / (#s - 1) * w, y + h - (v - lo) / span * h } end
    pen:poly(line, { color = alpha(it.change >= 0 and th.success or th.error, 215), thickness = 1.6 })
end

local function item(pen, it, kind, x, y, th)
    local picked = Deal.pay == it.id or Deal.get == it.id
    local held = Market.have(it.id)
    local mark = kind == "mine" and not Market.is_fiat(it.id)
    local mover, mclick = false, false
    if mark then mover, mclick = pen:hit(x + TW - 27, y, 27, 27) end
    local over, click, right = pen:hit(x, y, TW, TH)
    local tone = picked and (Deal.pay == it.id and th.accent2 or th.accent) or th.muted
    pen:rect(x, y, TW, TH, { color = picked and alpha(tone, 34) or alpha(th.raised, over and 255 or 125), rounding = 12, border = alpha(tone, picked and 220 or over and 150 or 32), border_width = 1.1 })
    local path = Art.base(it.id)
    local size = over and 52 or 48
    if path then pen:image(x + 32 - size / 2, y + 31 - size / 2, path, size) end
    if held > 0 then pen:text(x + 32, y + 54, "× " .. Market.number(held), 11.5, th.accent, "center", "semibold") end
    local lines = pen:wrap(it.name, mark and 92 or 114, 12.5, "medium")
    pen:text(x + 64, y + (lines[2] and 8 or 15), lines[1], 12.5, th.text, nil, "medium")
    if lines[2] then pen:text(x + 64, y + 23, lines[2], 12.5, th.text, nil, "medium") end
    local under = kind == "mine" and Market.money(it.worth > 0 and it.worth or nil) or Market.money(it.chaos)
    pen:text(x + 64, y + 47, pen:fit(under, 80, 13, "semibold"), 13, under == "no price" and th.muted or GOLD, nil, "semibold")
    if kind == "rise" then
        pen:text(x + TW - 9, y + 48, string.format("+%.0f %%", it.change), 12, th.success, "right", "semibold")
    else
        spark(pen, it, x + TW - 41, y + 48, 32, 13, th)
    end
    if table.find(Deal.favourites, it.id) then pen:icon(x + 4, y + 4, "sparkles", 11, GOLD) end
    if mark then
        local on = Deal.marks[it.id]
        pen:circle(x + TW - 14, y + 14, 7.5, { color = on and th.accent or { 9, 12, 21, 255 } })
        pen:circle(x + TW - 14, y + 14, 7.5, { border = alpha(on and th.accent or th.text2, mover and 255 or 120), border_width = 1.2 })
        if on then pen:icon(x + TW - 19, y + 9, "check", 10, { 9, 14, 20, 255 }) end
        if mclick then
            Deal.marks[it.id] = not on or nil
            return
        end
    end
    if right then Deal.star(it.id) end
    if not click then return end
    if kind == "mine" and Deal.slot ~= "pay" then Deal.sell(it.id) else Deal.pick(it.id) end
end

local function pair(pen, r, x, y, th)
    local a, b = Market.items[r.pay], Market.items[r.get]
    if not a or not b then return end
    local over, click = pen:hit(x, y, TW, TH)
    pen:rect(x, y, TW, TH, { color = alpha(th.raised, over and 255 or 125), rounding = 12, border = alpha(over and th.accent or th.muted, over and 170 or 32), border_width = 1.1 })
    local pa, pb = Art.base(r.pay), Art.base(r.get)
    if pa then pen:image(x + 6, y + 18, pa, 36) end
    if pb then pen:image(x + 54, y + 18, pb, 36) end
    pen:icon(x + 42, y + 30, "chevron-right", 12, th.accent)
    pen:text(x + 95, y + 19, pen:fit(a.name, 86, 12, "medium"), 12, th.text2, nil, "medium")
    pen:text(x + 95, y + 38, pen:fit(b.name, 86, 12, "medium"), 12, th.text, nil, "medium")
    if click then Deal.repeat_pair(r) end
end

local EMPTY = {
    mine = "Nothing tradable found. Load your stash at the top right.",
    stars = "Right click any item to keep it here.",
    again = "Your last pairs show up here after the first trade.",
}

local function grid(pen, th, dt)
    local list, kind = content()
    local rows = math.ceil(#list / COLS)
    local span = rows * (TH + GAP) - GAP
    local most = math.max(0, math.ceil((span - GRID_H) / (TH + GAP)))
    scroll = math.clamp(scroll - pen:scroll(0, GRID_Y, 780, GRID_H) * 1, 0, most)
    scroll = math.floor(scroll + 0.5)
    glide += (scroll - glide) * (th.reduce_motion and 1 or 1 - math.exp(-dt / 45))
    if math.abs(scroll - glide) < 0.02 then glide = scroll end
    if #list == 0 then
        pen:text(390, GRID_Y + 130, Picker.query:find("%S") and "Nothing matches your search." or Market.priced and (EMPTY[Picker.tab] or "Nothing here right now.") or "Loading prices", 14, th.muted, "center")
        return
    end
    local first = math.floor(glide + 0.5)
    for i = first * COLS + 1, math.min(#list, (first + ROWS) * COLS) do
        local col, row = (i - 1) % COLS, (i - 1) // COLS - first
        local x, y = col * (TW + GAP), GRID_Y + row * (TH + GAP)
        if kind == "pair" then pair(pen, list[i], x, y, th) else item(pen, list[i], kind, x, y, th) end
    end
    if most > 0 then
        local len = math.max(24, GRID_H * ROWS / rows)
        pen:rect(776, GRID_Y + (GRID_H - len) * glide / most, 4, len, { color = alpha(th.accent, 140), rounding = 2 })
    end
end

local function bulk(pen, th)
    local y = 384
    local n, worth = Deal.marked()
    if n == 0 then
        local text = Picker.tab == "mine" and Picker.query == "" and "Click sells it.  Tick the circle to sell several at once.  Right click keeps a favourite." or "Click fills the marked side.  Right click keeps a favourite."
        pen:text(2, y + 10, text, 12, th.muted)
        return
    end
    pen:rect(0, y, 780, 36, { color = alpha(th.accent, 28), rounding = 12, border = alpha(th.accent, 120), border_width = 1 })
    pen:text(14, y + 9, n .. (n == 1 and " item marked, about " or " items marked, about ") .. Market.money(worth), 13.5, th.text, nil, "semibold")
    if n > Dealer.free then pen:text(330, y + 10, "only " .. Dealer.free .. " free order slots", 12, th.warning) end
    if pen:chip(500, y + 5, 70, 26, "Clear", {}) then Deal.marks = {} end
    if pen:chip(576, y + 5, 196, 26, "Sell marked", { on = true, icon = "coins", off = Dealer.busy() or Dealer.free < 1 }) then Deal.sell_marked() end
end

function Picker.reset()
    Picker.query, scroll, glide, typing = "", 0, 0, false
end

function Picker.draw(pen, th, dt, now)
    box(pen, th, now)
    search()
    local tip, at = tabs(pen, th)
    heading(pen, th)
    grid(pen, th, dt)
    bulk(pen, th)
    if tip then bubble(pen, tip, at, th) end
end

return Picker
