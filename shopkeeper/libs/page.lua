local S = require("shop")
local Pricer = require("pricer")
local Coins = require("coins")
local Goods = require("goods")
local Showcase = require("showcase")
local Art = require("art")
local Skin = require("skin")
local fit = require("fit")

local kit = core.ui.kit
local alpha = Skin.alpha
local SHOW_H, TILE_H, COLS, ROWS, GAP = 270, 78, 3, 4, 8
local CHIP_H, CHIP_GAP = 26, 6
local NOTE_MS = 15000

local Page = {}
local cfg, save = nil, nil
local goods_page = 0

function Page.setup(config, on_change)
    cfg, save = config, on_change
end

local function image(p, it, x, y, size)
    local path = Art.item(it.visual_id) or Art.base(it.id)
    if path then p:image(x, y, path, { width = size, height = size }) end
end

local function pager(page, total, per)
    local pages = math.max(1, math.ceil(total / per))
    page = math.clamp(page, 0, pages - 1)
    if pages == 1 then return page end
    if kit.button("", { kind = "ghost", icon = "chevron-left" }) then page = math.max(0, page - 1) end
    kit.same_line()
    if kit.button("", { kind = "ghost", icon = "chevron-right" }) then page = math.min(pages - 1, page + 1) end
    kit.same_line()
    kit.text(page + 1 .. " / " .. pages, { muted = true })
    return page
end

local function note_line(fallback)
    local note = S.note
    if note and core.get_update_time() - note.at < NOTE_MS then
        kit.callout(note.kind, note.text)
    elseif fallback then
        kit.text(fallback, { muted = true })
    end
end

local function shop_card()
    kit.card("", function()
        kit.canvas(nil, SHOW_H, function(p) Showcase.draw(p, S, cfg) end)
        kit.space(6)
        local due = S.due_count()
        if S.busy() then
            local job = S.run or Pricer.job
            if kit.button("Stop", { kind = "danger", icon = "x" }) then S.stop() end
            kit.same_line()
            kit.text(job.text, { muted = true })
            local done = S.run and (S.run.listed or S.run.lowered or 0) or Pricer.job and Pricer.job.done or 0
            kit.meter(math.clamp(done / math.max(1, job.total), 0, 1))
            return
        end
        local parts = {}
        if due > 0 then parts[#parts + 1] = "lower " .. due end
        if S.earned > 0 then parts[#parts + 1] = "collect" end
        if kit.button(#parts > 0 and "Do the rounds: " .. table.concat(parts, ", ") or "Do the rounds", { kind = #parts > 0 and "primary" or "secondary", icon = "store" }) then S.start_round() end
        kit.tooltip("Walks to Ange, opens your shop, lowers what is due and collects your earnings")
        kit.same_line()
        if #S.shop > 1 then
            if kit.button("", { kind = "ghost", icon = "chevron-left" }) then Showcase.turn(-1) end
            kit.same_line()
            if kit.button("", { kind = "ghost", icon = "chevron-right" }) then Showcase.turn(1) end
            kit.same_line()
        end
        note_line(#S.shop .. " for sale. " .. (due > 0 and due .. " did not sell long enough and can go down." or "Nothing needs a new price right now."))
    end)
end

local function source_chips()
    local th = core.ui.theme()
    local width = kit.width() or 600
    local spots, x, y = {}, 0, 0
    kit.canvas(width, S.chip_h or CHIP_H, function(p)
        for i, src in ipairs(S.sources) do
            local w = math.min(150, p:measure(src.name, { size = 12, font = "medium" }) + 22)
            if x + w > width then x, y = 0, y + CHIP_H + CHIP_GAP end
            spots[i] = { x, y, w }
            x += w + CHIP_GAP
        end
        for i, src in ipairs(S.sources) do
            local s = spots[i]
            local on = src.key == S.source
            local over, clicked = p:hit(s[1], s[2], s[3], CHIP_H)
            p:rect(s[1], s[2], s[3], CHIP_H, { color = on and th.accent or alpha(th.raised, over and 255 or 160), rounding = 13, border = alpha(on and th.accent or th.muted, over and 200 or 60), border_width = 1 })
            p:text(s[1] + s[3] / 2, s[2] + 6, fit(p, src.name, s[3] - 14, { size = 12, font = "medium" }), { size = 12, font = "medium", align = "center", color = on and th.ink or th.text2 })
            if clicked and not on and not S.busy() then
                S.pick_source(src.key)
                save()
                goods_page = 0
            end
        end
    end)
    S.chip_h = y + CHIP_H
end

local function step_of(amount)
    return amount < 10 and 1 or amount < 50 and 5 or 10
end

local function small(p, x, y, icon, th)
    local over, clicked = p:hit(x, y, 22, 22)
    p:rect(x, y, 22, 22, { color = alpha(th.raised, over and 255 or 170), rounding = 6, border = alpha(th.muted, over and 200 or 70), border_width = 1 })
    p:icon(x + 5, y + 5, icon, { size = 12, color = over and th.text or th.text2 })
    return clicked
end

local hovered

local function detail(row)
    if row.class == "Map" then
        local b = row.properties or {}
        return (row.corrupted and "Corrupted, " or "") .. "+" .. (b.pack_size or 0) .. " % pack, +" .. (b.item_rarity or 0) .. " % rarity"
    end
    local mods = Goods.mods(row)
    if #mods == 0 then return row.rarity == "unique" and "Unique, " .. tostring(row.name) or "No mods" end
    return #mods .. (#mods == 1 and " mod: " or " mods: ") .. mods[1]
end

local function tile(p, g, x, y, w, th)
    local price = S.price(g)
    local on = S.picked[g.key] ~= nil
    local ready = price and price.amount
    local over, clicked = p:hit(x, y, w - (ready and 60 or 0), TILE_H)
    if over then hovered = g end
    Skin.tile(p, x, y, w, TILE_H, on, over, 10)
    image(p, g.row, x + 8, y + 11, 54)
    if on then
        p:circle(x + 16, y + 16, 9, { color = th.accent })
        p:icon(x + 10, y + 10, "check", { size = 12, color = th.ink })
    end
    local room = w - 72 - (ready and 64 or 8)
    p:text(x + 70, y + 8, fit(p, g.name, room, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = th.text })
    p:text(x + 70, y + 26, fit(p, detail(g.row), room, { size = 11 }), { size = 11, color = th.muted })
    if not price then
        p:text(x + 70, y + 48, "Not priced yet", { size = 12, color = th.muted })
    elseif not ready then
        p:text(x + 70, y + 48, fit(p, price.why, room, { size = 12 }), { size = 12, color = th.warning })
        if small(p, x + w - 30, y + 28, "pencil", th) then S.set_price(g, 1, "chaos") end
        return
    else
        local color = price.conf == "sure" and th.success or price.conf == "yours" and th.accent or th.warning
        p:circle(x + 74, y + 51, 4, { color = color })
        p:text(x + 84, y + 42, Coins.text(price.amount, price.code), { size = 15, font = "bold", color = th.text })
        p:text(x + 70, y + 61, fit(p, (price.conf == "rough" and "Unsure: " or "") .. price.why, w - 78, { size = 10 }), { size = 10, color = price.conf == "rough" and th.warning or th.muted })
        local step = step_of(price.amount)
        if small(p, x + w - 54, y + 8, "minus", th) then
            local down = step_of(price.amount - 1)
            S.set_price(g, math.max(1, price.amount - math.min(step, down)), price.code)
        end
        if small(p, x + w - 28, y + 8, "plus", th) then S.set_price(g, price.amount + step, price.code) end
        local hot, swap = p:hit(x + w - 54, y + 34, 48, 22)
        p:rect(x + w - 54, y + 34, 48, 22, { color = alpha(th.raised, hot and 255 or 170), rounding = 6, border = alpha(th.muted, hot and 200 or 70), border_width = 1 })
        p:icon(x + w - 37, y + 38, "refresh-cw", { size = 13, color = hot and th.text or th.text2 })
        if swap then
            local code = Coins.cycle(price.code)
            S.set_price(g, math.max(1, math.floor(Coins.worth(price.amount, price.code) / Coins.value(code) + 0.5)), code)
        end
    end
    if clicked then S.toggle(g) end
end

local function goods_card()
    kit.card("What do you want to sell?", function()
        local th = core.ui.theme()
        source_chips()
        kit.space(8)
        local per = COLS * ROWS
        goods_page = math.clamp(goods_page, 0, math.max(0, math.ceil(#S.goods / per) - 1))
        if #S.goods == 0 then
            kit.empty("package", S.loading and "Loading this tab" or "Nothing to sell here", "Pick another tab above. Currency and other stacks belong on the Currency Exchange.")
        else
            local shown = math.min(per, #S.goods - goods_page * per)
            hovered = nil
            kit.canvas(nil, math.ceil(shown / COLS) * (TILE_H + GAP) - GAP, function(p)
                local w = (p:size() - GAP * (COLS - 1)) / COLS
                for i = 1, shown do tile(p, S.goods[goods_page * per + i], (i - 1) % COLS * (w + GAP), (i - 1) // COLS * (TILE_H + GAP), w, th) end
            end)
            local lines = hovered and Goods.mods(hovered.row) or {}
            if #lines > 0 then
                local price = S.price(hovered)
                kit.tooltip(table.concat(lines, "\n") .. (price and "\n\n" .. price.why or ""))
            end
        end
        kit.space(8)
        if S.busy() then return end
        local todo, chosen, worth = S.unpriced(), 0, 0
        if Coins.ready() then chosen, worth = S.chosen() end
        if todo > 0 then
            if kit.button("Find prices for " .. todo, { kind = chosen == 0 and "primary" or "secondary", icon = "search" }) then S.find_prices() end
            kit.tooltip("Opens the market and compares each item with offers like it. Compares every mod. Takes about 3 to 25 seconds per item.")
            kit.same_line()
        elseif #S.goods > 0 then
            if kit.button("Price again", { kind = "secondary", icon = "refresh-cw" }) then S.forget_prices() end
            kit.same_line()
        end
        if chosen > 0 then
            if kit.button("Put " .. chosen .. " up for sale, " .. Coins.sum(worth), { kind = "primary", icon = "store" }) then S.start_sale() end
            kit.same_line()
        end
        goods_page = pager(goods_page, #S.goods, per)
    end)
end

local function number(label, key, opts, detail_text)
    kit.field(label, function()
        local ch, v = kit.number(key, cfg[key], opts)
        if ch then
            cfg[key] = v
            save()
        end
    end, { detail = detail_text })
end

local function rules_card()
    kit.card("Your price rules", function()
        number("Undercut", "undercut", { min = 0, max = 50, unit = "%" }, "Below the usual price")
        local ch, on = kit.toggle("Lower what does not sell", cfg.lower)
        kit.tooltip("Only touches items you put up here, and only when you press Do the rounds")
        if ch then
            cfg.lower = on
            save()
        end
        kit.reveal("lower", cfg.lower, function()
            number("Lower by", "drop", { min = 1, max = 50, unit = "%" })
            number("Every", "every", { min = 1, max = 168, step = 1, unit = "h" })
            number("Never below", "floor", { min = 5, max = 100, step = 5, unit = "%" }, "Of the first price")
        end)
    end)
end

local function sales_card()
    kit.card("Sold", function()
        local th = core.ui.theme()
        if #S.sales == 0 then
            kit.empty("coins", "No sales read yet", "They show up after your first round.")
            return
        end
        local n = math.min(6, #S.sales)
        kit.canvas(nil, n * 34, function(p)
            local w = p:size()
            for i = 1, n do
                local it, y = S.sales[i], (i - 1) * 34
                image(p, it, 0, y + 2, 28)
                p:text(36, y + 8, fit(p, it.name, w - 130, { size = 13 }), { size = 13, color = th.text })
                p:text(w, y + 8, Coins.text(it.amount, it.code), { size = 13, font = "semibold", align = "right", color = th.success })
            end
        end)
    end)
end

function Page.draw()
    kit.heading("Shopkeeper", { icon = "store" })
    shop_card()
    kit.space(10)
    kit.columns({ 71, 29 }, function(i)
        if i == 1 then
            goods_card()
        else
            rules_card()
            sales_card()
        end
    end)
end

return Page
