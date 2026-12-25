local V = require("vault")
local Hero = require("hero")
local Art = require("art")
local Skin = require("skin")
local Money = require("money")
local fit = require("fit")

local kit = core.ui.kit
local alpha = Skin.alpha
local HERO_H, SHELF_H, SHELF_N, ROW, ROWS = 400, 164, 8, 42, 4
local DAY = 86400

local Page = {}
local picked, shelf, view, chart = nil, 0, 1, 1

local function filtered()
    if not picked then return V.items end
    local out = {}
    for _, it in ipairs(V.items) do
        if it.group == picked then out[#out + 1] = it end
    end
    if #out == 0 then picked = nil end
    return #out > 0 and out or V.items
end

local function image(p, it, x, y, size)
    local path = Art.item(it.visual_id) or Art.base(it.id)
    if path then p:image(x, y, path, { width = size, height = size }) end
end

local function sparkline(p, trend, x, y, w, h, color)
    local lo, hi = math.huge, -math.huge
    for _, t in ipairs(trend) do lo, hi = math.min(lo, t), math.max(hi, t) end
    local points = {}
    for i, t in ipairs(trend) do points[i] = { x + (i - 1) / (#trend - 1) * w, y + h - (hi > lo and (t - lo) / (hi - lo) or 0.5) * h } end
    p:polyline(points, { color = color, thickness = 2 })
    p:circle(points[#points][1], points[#points][2], 3, { color = color })
end

local function hero_card(list)
    kit.card("", function()
        local pick = nil
        kit.canvas(nil, HERO_H, function(p) pick = Hero.draw(p, V, picked, list) end)
        if pick then
            picked = picked ~= pick and pick or nil
            shelf = 0
        end
        kit.space(6)
        if kit.button("Count again", { kind = "secondary", icon = "refresh-cw" }) then
            Hero.reset()
            V.refresh()
        end
        kit.same_line()
        if V.problem or V.busy then
            kit.text(V.problem or V.busy, { muted = true })
        elseif V.unpriced > 0 then
            kit.text(Money.grouped(V.unpriced) .. " of " .. Money.grouped(V.count) .. " items have no market price and are not counted.", { muted = true })
        else
            kit.text(Money.grouped(V.count) .. " items counted.", { muted = true })
        end
    end)
end

local function chart_card()
    kit.card("How it changed", function()
        local ch, i = kit.segmented("chart", { "This week's market", "My history" }, chart)
        if ch then chart = i end
        kit.space(6)
        local values, labels = {}, {}
        if chart == 1 then
            for d, chaos in ipairs(V.week) do
                values[d] = chaos / Money.divine
                local ago = #V.week - d
                labels[d] = ago == 0 and "Today" or ago == 1 and "Yesterday" or ago .. " days ago"
            end
        else
            local time = core.get_utc_time().epoch
            for n, point in ipairs(V.history) do
                values[n] = point[2]
                local ago = time - point[1]
                labels[n] = ago < 3600 and math.floor(ago / 60) .. " min ago" or ago < DAY and math.floor(ago / 3600) .. " h ago" or math.floor(ago / DAY) .. " d ago"
            end
        end
        if #values < 2 then
            kit.empty("clock", chart == 1 and "No trend yet" or "Your history starts now", chart == 2 and "Every time your vault changes, a point is added here." or nil)
            return
        end
        kit.chart(values, { kind = "area", height = 118, labels = labels })
        local change = chart == 1 and V.total - V.week[1] or V.since_yesterday()
        local th = core.ui.theme()
        if change then
            kit.text(Money.signed(change) .. (chart == 1 and " this week from prices alone" or " since yesterday"), { color = change < 0 and th.error or th.success })
        else
            kit.text("In Divine Orbs. Come back tomorrow for a daily change.", { muted = true })
        end
    end)
end

local function mover_rows(list)
    local th = core.ui.theme()
    kit.canvas(nil, ROWS * ROW, function(p)
        local w = p:size()
        for i = 1, math.min(ROWS, #list) do
            local it = list[i]
            local y = (i - 1) * ROW
            local good = it.delta > 0
            local color = good and th.success or th.error
            p:rect(0, y, w, ROW - 6, { gradient = { alpha(color, 30), alpha(color, 0) }, rounding = 8 })
            image(p, it, 6, y + 3, 30)
            p:text(42, y + 3, fit(p, it.name, w - 180, { size = 13, font = "medium" }), { size = 13, font = "medium", color = th.text })
            p:text(42, y + 19, fit(p, it.advice and view == 2 and it.advice or Money.text(it.chaos), w - 180, { size = 11 }), { size = 11, color = th.muted })
            sparkline(p, it.trend, w - 128, y + 8, 46, 18, color)
            p:text(w - 6, y + 3, view == 2 and Money.text(it.chaos) or Money.signed(it.delta), { size = 13, font = "semibold", align = "right", color = view == 2 and th.text or color })
            p:text(w - 6, y + 19, Money.percent(it.growth - 1), { size = 11, align = "right", color = color })
        end
    end)
end

local function movers_card()
    kit.card("This week", function()
        local ch, i = kit.segmented("movers", { "Winners", "Sell now", "Losers" }, view)
        if ch then view = i end
        kit.space(6)
        local list = view == 1 and V.up or view == 2 and V.sell or V.down
        if #list == 0 then
            kit.empty(view == 2 and "circle-check" or "coins", view == 2 and "Nothing stands out" or "Nothing here", view == 2 and "None of your bigger stacks is peaking or falling for days." or nil)
            return
        end
        mover_rows(list)
    end)
end

local function shelf_card(list)
    local title = "Top treasures"
    for _, g in ipairs(V.groups) do
        if g.key == picked then title = g.label end
    end
    kit.card(title, function()
        local th = core.ui.theme()
        local pages = math.max(1, math.ceil(#list / SHELF_N))
        shelf = math.clamp(shelf, 0, pages - 1)
        if #list == 0 then
            kit.empty("coins", V.ready and "Nothing with a market price" or "Not counted yet")
            return
        end
        local colors = {}
        for _, g in ipairs(V.groups) do colors[g.key] = g.color end
        kit.canvas(nil, SHELF_H, function(p)
            local w, gap = p:size(), 10
            local side = 30
            local cw = (w - side * 2 - gap * (SHELF_N - 1)) / SHELF_N
            for n = 0, 1 do
                local x = n == 0 and 0 or w - 22
                local can = n == 0 and shelf > 0 or n == 1 and shelf < pages - 1
                local over, clicked = p:hit(x, 0, 22, SHELF_H)
                if can then
                    if over then p:rect(x, 0, 22, SHELF_H, { color = alpha(th.raised, 220), rounding = 6 }) end
                    p:icon(x + 2, SHELF_H / 2 - 9, n == 0 and "chevron-left" or "chevron-right", { size = 18, color = over and th.text or th.muted })
                    if clicked then shelf += n == 0 and -1 or 1 end
                end
            end
            for i = 1, SHELF_N do
                local rank = shelf * SHELF_N + i
                local it = list[rank]
                if not it then break end
                local x = side + (i - 1) * (cw + gap)
                local color = colors[it.group] or th.muted
                local over = p:hit(x, 0, cw, SHELF_H)
                local lift = over and 4 or 0
                p:rect(x, 0, cw, SHELF_H, { gradient = { alpha(color, over and 70 or 38), alpha(th.raised, 130) }, vertical = true, rounding = 10, border = alpha(color, over and 230 or 80), border_width = 1 })
                p:circle(x + cw / 2, 46, 40, { color = alpha(color, over and 120 or 70), edge = alpha(color, 0) })
                image(p, it, x + cw / 2 - 29, 17 - lift, 58)
                p:text(x + 8, 6, tostring(rank), { size = 11, font = "bold", color = rank <= 3 and th.accent or th.muted })
                p:text(x + cw - 8, 6, "x" .. Money.grouped(it.stack), { size = 11, align = "right", color = th.text2 })
                p:text(x + cw / 2, 82, fit(p, it.name, cw - 12, { size = 12, font = "medium" }), { size = 12, font = "medium", align = "center", color = th.text })
                p:text(x + cw / 2, 101, Money.text(it.chaos), { size = 17, font = "bold", align = "center", color = th.text })
                if over then
                    p:text(x + cw / 2, 126, fit(p, "Tab " .. tostring(it.tab), cw - 12, { size = 11 }), { size = 11, align = "center", color = th.text2 })
                elseif it.growth then
                    local steady = math.abs(it.growth - 1) < 0.005
                    p:text(x + cw / 2, 126, steady and "steady" or Money.percent(it.growth - 1) .. " this week", { size = 11, align = "center", color = steady and th.muted or it.growth > 1 and th.success or th.error })
                else
                    p:text(x + cw / 2, 126, "no trend", { size = 11, align = "center", color = th.muted })
                end
                p:bar(x + 10, SHELF_H - 14, cw - 20, 4, it.chaos / V.total, { color = color, track = alpha(th.muted, 40), rounding = 2 })
            end
        end)
    end)
end

function Page.draw()
    kit.heading("Wealth Vault", { icon = "coins" })
    local list = filtered()
    kit.columns({ 63, 37 }, function(i)
        if i == 1 then
            hero_card(list)
        else
            chart_card()
            movers_card()
        end
    end)
    kit.space(10)
    shelf_card(list)
end

return Page
