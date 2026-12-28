local Market = require("market")
local Dealer = require("dealer")
local Deal = require("deal")
local Surface = require("surface")
local Pen = require("pen")
local Hero = require("hero")
local Picker = require("picker")
local Side = require("side")
local Art = require("art")

local kit = core.ui.kit
local alpha = Pen.alpha
local WIDE, TALL = 1172, 968
local PANEL = 0.617
local NOTE_MS, TOAST_MS, GROW_MS, GLIDE_MS = 7000, 9000, 220, 55

local cfg = core.storage.get("config") or {}
for k, v in pairs({ toast = true, guard = 15, original_overlay = false }) do
    if cfg[k] == nil then cfg[k] = v end
end
Deal.guard = cfg.guard
Deal.load()
Dealer.history = core.storage.get("history") or {}

local left_open, right_open, centre = false, false, nil
local in_game, shown, was_open = false, false, false
local opened_at, drawn_at = 0, 0
local toasts = {}

Dealer.listen(function(o)
    if not cfg.toast then return end
    table.insert(toasts, 1, { at = core.get_update_time(), id = o.want and o.want.id, text = Market.number(o.bought or 0) .. " " .. (o.want and o.want.name or "items") .. " ready" })
    toasts[4] = nil
end, function()
    core.storage.set("history", Dealer.history)
end)

local function close()
    Surface.reset()
    Hero.close()
end

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    if not in_game then return end
    local now = core.get_update_time()
    Dealer.tick(now)
    if Dealer.open ~= was_open then
        was_open = Dealer.open
        shown = false
        close()
        Picker.reset()
        Market.touch()
    end
    if Dealer.handover then
        Dealer.handover, shown = false, false
        close()
    end
    if not Dealer.open then return end
    left_open = core.game_ui.is_open("stash") == true or core.game_ui.is_open("guild_stash") == true
    right_open = core.game_ui.is_open("inventory") == true
    Market.tick(now)
    if not Market.ready then return end
    if not Dealer.busy() then
        if Dealer.best then Deal.adopt() end
        Dealer.look(Deal.get, Deal.pay)
    end
end

local function header(pen, th, now)
    pen:icon(26, 21, "coins", 25, th.accent)
    pen:text(62, 18, "Coinflow", 23, th.text, nil, "bold")
    local note = Dealer.note
    local tone = th.text2
    local text = "Your tradable items are worth " .. Market.money(Market.wealth)
    if note and now - note.at < NOTE_MS then
        text, tone = note.text, note.kind == "error" and th.error or note.kind == "success" and th.success or th.text2
    end
    pen:text(186, 26, pen:fit(text, 480, 13.5, "medium"), 13.5, tone, nil, "medium")
    pen:text(WIDE - 330, 26, Market.number(Dealer.gold) .. " gold", 13, Hero.GOLD, "right", "medium")
    if pen:chip(WIDE - 316, 18, 128, 30, "Load stash", { icon = "package", size = 12.5, off = Dealer.busy() }) then Dealer.push({ { kind = "stash" } }) end
    if pen:chip(WIDE - 180, 18, 156, 30, "Game window", { icon = "x", size = 12.5 }) then
        shown = false
        close()
    end
end

local function pill(p, k, middle, th, now)
    local w, h = 190 * k, 38 * k
    local x, y = middle - w / 2, 44 * k
    local pen = Pen.new(p, k, x, y)
    local click, over = Surface.pane("pill", x, y, w, h)
    pen:glow(0, 0, 190, 38, alpha(th.accent, over and 110 or 60), 12, 19)
    pen:rect(0, 0, 190, 38, { color = { 14, 19, 32, 250 }, rounding = 19, border = alpha(th.accent, over and 255 or 170), border_width = 1.4 })
    pen:icon(22, 10, "coins", 18, th.accent)
    pen:text(108, 10, "Open Coinflow", 14, th.text, "center", "semibold")
    local note = Dealer.note
    if note and note.kind == "error" and now - note.at < NOTE_MS then
        local wide = pen:width(note.text, 13, "medium") + 32
        pen:rect(95 - wide / 2, 46, wide, 30, { color = { 14, 19, 32, 250 }, rounding = 12, border = alpha(th.warning, 180), border_width = 1.2 })
        pen:text(95, 53, note.text, 13, th.text, "center", "medium")
    end
    if click then shown, opened_at = true, now end
end

local function toast(p, k, w, th, now)
    for i = #toasts, 1, -1 do
        local t = toasts[i]
        local age = now - t.at
        if age > TOAST_MS then
            table.remove(toasts, i)
        else
            local a = math.min(1, age / 250, (TOAST_MS - age) / 500)
            local pen = Pen.new(p, k, w / 2 - 150 * k, (74 + (i - 1) * 62) * k)
            pen:rect(0, 0, 300, 54, { color = { 14, 19, 32, 240 * a }, rounding = 15, border = alpha(th.success, 190 * a), border_width = 1.3 })
            local path = t.id and Art.base(t.id)
            if path then pen:image(10, 8, path, 38, 255 * a) end
            pen:text(58, 9, pen:fit(t.text, 230, 14.5, "semibold"), 14.5, alpha(th.text, 255 * a), nil, "semibold")
            pen:text(58, 29, "Order finished at the Currency Exchange", 11.5, alpha(th.text2, 255 * a))
        end
    end
end

function on_render()
    if not in_game then return end
    local p, now = core.render.painter(), core.get_update_time()
    local th = core.ui.theme()
    Pen.theme = th
    local w, h = p:size()
    if #toasts > 0 then toast(p, h / 1080, w, th, now) end
    if not Dealer.open then return end
    -- Native game panels are composited above game painters on some clients.
    -- The Unlisted workspace is drawn after them, so use it by default.
    if not cfg.original_overlay then return end
    local from, to = left_open and h * PANEL or 0, right_open and w - h * PANEL or w
    if left_open and right_open then from, to = 0, w end
    local k = math.min(h / 1080, (to - from) / (WIDE + 24))
    local aim = (from + to) / 2
    local dt = now - drawn_at
    drawn_at = now
    if not centre or dt > 500 or th.reduce_motion or math.abs(aim - centre) < 0.5 then centre = aim end
    dt = math.clamp(dt, 0, 100)
    centre += (aim - centre) * (1 - math.exp(-dt / GLIDE_MS))
    if not shown then
        pill(p, k, centre, th, now)
        return
    end
    local grow = th.reduce_motion and 1 or math.clamp((now - opened_at) / GROW_MS, 0, 1)
    grow = 1 - (1 - grow) ^ 3
    local x, y = math.clamp(centre - WIDE * k / 2, 0, w - WIDE * k), (h - TALL * k) / 2 + (1 - grow) * 26 * k
    Surface.begin(x, y, WIDE * k, TALL * k, now)
    if Market.ready then Deal.update(now) end
    local pen = Pen.new(p, k, x, y)
    p:rect(from, 0, to - from, h, { color = { 4, 6, 12, 165 * grow } })
    pen:glow(0, 0, WIDE, TALL, { 0, 0, 0, 200 * grow }, 34, 26)
    pen:rect(0, 0, WIDE, TALL, { gradient = { { 13, 18, 31, 255 }, { 7, 10, 18, 255 } }, vertical = true, rounding = 26, border = alpha(th.accent, 90), border_width = 1.3 })
    pen:circle(WIDE * 0.33, 190, 330, { color = alpha(th.accent, 16), edge = alpha(th.accent, 0) })
    header(pen, th, now)
    if not Market.ready then
        pen:text(WIDE / 2, TALL / 2, "Reading the exchange", 18, th.text2, "center", "medium")
        return
    end
    local main = Pen.new(p, k, x + 24 * k, y + 64 * k)
    Hero.draw(main, th, now)
    Picker.draw(Pen.new(p, k, x + 24 * k, y + 530 * k), th, dt, now)
    Side.draw(Pen.new(p, k, x + 816 * k, y + 64 * k), th, now)
    Hero.keypad(main, th)
end

function on_exchange_changed(what)
    if what == "orders" then Dealer.changed() end
end

function on_inventory_changed()
    Market.touch()
end

function on_stash_changed()
    Market.touch()
end

function on_area_change()
    Dealer.leave()
    was_open = false
    close()
end

local function set(id, value)
    cfg[id] = value
    core.storage.set("config", cfg)
end

local function setting(label, id)
    local changed, value = kit.toggle(label, cfg[id])
    if changed then
        set(id, value)
        if id == "original_overlay" then shown = false close() end
    end
end

-- Workspace controls use the very same Deal/Dealer instances as the original
-- overlay; no new order-placement, cancellation or packet paths are added.
local choices, names, choice_at = {}, {}, -1
local order_id, order_confirm, order_confirm_at = nil, nil, 0
local function item_name(id)
    local item = id and Market.items[id]
    return item and item.name or id or "Select currency"
end

local function currency_choices()
    if #Market.list == choice_at then return end
    choice_at = #Market.list
    choices, names = table.clone(Market.list), {}
    table.sort(choices, function(a, b)
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
    for i, it in ipairs(choices) do names[i] = it.name end
end

local function currency_field(side, label)
    local current = 0
    for i, it in ipairs(choices) do if it.id == Deal[side] then current = i break end end
    kit.field(label, function()
        local changed, idx = kit.dropdown("coinflow_" .. side, names, current, { search = true, placeholder = "Select currency" })
        if changed and choices[idx] and not Dealer.busy() then Deal.coin(side, choices[idx].id) end
    end)
end

local function workspace_trade(now)
    currency_choices()
    kit.columns({ 3, 2 }, function(i)
        if i == 1 then
            kit.card("Trade", function()
                currency_field("pay", "You pay")
                currency_field("get", "You receive")
                if kit.button("Swap currencies", { icon = "refresh-cw" }) and not Dealer.busy() then Deal.swap() end
                kit.field("Amount to set", function()
                    local changed, idx = kit.dropdown("coinflow_drive", { "You pay", "You receive" }, Deal.drive == "pay" and 1 or 2)
                    if changed and not Dealer.busy() then
                        local side = idx == 1 and "pay" or "get"
                        Deal.set(side, Deal.shown(side) or 1)
                    end
                end)
                kit.field("Quantity", function()
                    local changed, n = kit.number("coinflow_amount", Deal.amount, { min = 1, max = 999999, step = 1 })
                    if changed and not Dealer.busy() then Deal.set(Deal.drive, n) end
                end)
                if Deal.pay and kit.button("Use all available", { icon = "package" }) and not Dealer.busy() then Deal.set("pay", math.max(1, Market.have(Deal.pay))) end
                kit.field("Price mode", function()
                    local modes = { "now", "first", "best" }
                    local changed, idx = kit.dropdown("coinflow_mode", { "Right now", "First in line", "Top price" }, table.find(modes, Deal.mode) or 1)
                    if changed and modes[idx] and not Dealer.busy() then Deal.choose(modes[idx]) end
                end)
                Deal.update(now)
                local q = Deal.quote
                if q then
                    kit.text(Market.number(q.pay) .. " " .. item_name(Deal.pay) .. " for " .. Market.number(q.get) .. " " .. item_name(Deal.get))
                    kit.text(Market.number(q.fee or 0) .. " gold fee", { muted = true })
                end
                if Dealer.note then kit.text(Dealer.note.text, { muted = true }) end
                if Dealer.busy() then
                    kit.text("Working")
                    if Dealer.stoppable() and kit.button("Stop", { kind = "danger" }) then Dealer.stop() end
                elseif Deal.block then
                    kit.text(Deal.block, { muted = true })
                    if Dealer.stuck and kit.button("Retry market") then Deal.go(now) end
                elseif q then
                    if Deal.warn then kit.text(Deal.warn) end
                    local label = Deal.warn and Deal.armed > 0 and now - Deal.armed < 3500 and "Confirm trade" or "Place order"
                    if kit.button(label, { kind = "primary" }) then Deal.go(now) end
                end
            end)
        else
            kit.card("Your items", function()
                kit.text("Tradable value: " .. Market.money(Market.wealth) .. " | Gold: " .. Market.number(Dealer.gold))
                if kit.button("Load stash", { icon = "package" }) and not Dealer.busy() then Dealer.push({ { kind = "stash" } }) end
                local selected = kit.list("coinflow_owned", #Market.mine, function(n)
                    local it = Market.mine[n]
                    return { title = it.name, detail = Market.number(Market.have(it.id)), image = Art.base(it.id) }
                end, { rows = 7, row_height = 32 })
                if selected and Market.mine[selected] and not Dealer.busy() then Deal.sell(Market.mine[selected].id) end
            end)
            kit.card("Orders (" .. tostring(#Dealer.orders) .. "/" .. tostring(Dealer.slots) .. ")", function()
                if #Dealer.orders == 0 then kit.text("No open orders", { muted = true }) return end
                local current
                for n, o in ipairs(Dealer.orders) do if o.id == order_id then current = n break end end
                local picked = kit.list("coinflow_orders", #Dealer.orders, function(n)
                    local o = Dealer.orders[n]
                    return { title = item_name(o.have and o.have.id) .. " → " .. item_name(o.want and o.want.id), detail = o.status, icon = "coins" }
                end, { rows = 4, selected = current, row_height = 32 })
                if picked and Dealer.orders[picked] then order_id, order_confirm = Dealer.orders[picked].id, nil end
                local o
                for _, row in ipairs(Dealer.orders) do if row.id == order_id then o = row break end end
                if o and not Dealer.busy() then
                    if o.can_collect_bought or o.can_collect_unsold then
                        if kit.button("Collect selected order") then Dealer.push({ { kind = "collect", id = o.id } }) end
                    elseif o.can_cancel then
                        local armed = order_confirm == o.id and now - order_confirm_at < 3500
                        if kit.button(armed and "Confirm cancel (no gold refund)" or "Cancel selected order", { kind = "danger" }) then
                            if armed then
                                Dealer.push({ { kind = "cancel", id = o.id, chain = o.id }, { kind = "collect", id = o.id, chain = o.id } })
                                order_confirm = nil
                            else order_confirm, order_confirm_at = o.id, now end
                        end
                    end
                end
                if not Dealer.busy() then
                    local ready = false
                    for _, row in ipairs(Dealer.orders) do if row.can_collect_bought or row.can_collect_unsold then ready = true break end end
                    if ready and kit.button("Collect all finished orders") then Deal.collect_all() end
                end
            end)
        end
    end)
end

function on_workspace()
    kit.heading("Coinflow", { icon = "coins" })
    if Dealer.open and Market.ready then
        workspace_trade(core.get_update_time())
    elseif Dealer.open then
        kit.text("Reading the currency exchange…")
    else
        kit.text("Open the Currency Exchange in game, then open this Coinflow page with Insert.", { muted = true })
    end
    kit.columns({ 2, 1 }, function(i)
        if i == 1 then
            kit.card("Your last trades", function()
                local list = Dealer.history
                if #list == 0 then
                    kit.empty("coins", "No trades yet", "Your trades will appear here.")
                    return
                end
                kit.list("trades", #list, function(n)
                    local t = list[n]
                    local a, b = Market.items[t.pay], Market.items[t.get]
                    return { title = Market.number(t.pay_n) .. " " .. (a and a.name or t.pay:match("[^/]+$")) .. " for " .. Market.number(t.get_n) .. " " .. (b and b.name or t.get:match("[^/]+$")), detail = os.date("%d.%m. %H:%M", t.at), icon = "coins" }
                end, { fill = true })
            end)
        else
            kit.card("Settings", function()
                setting("Use original in-game overlay (may be covered)", "original_overlay")
                setting("Tell me when an order is finished", "toast")
                kit.field("Skip bulk sales below the usual price by", function()
                    local changed, value = kit.number("guard", cfg.guard, { min = 1, max = 60, step = 1, unit = "%" })
                    if changed then
                        set("guard", value)
                        Deal.guard = value
                    end
                end)
            end)
        end
    end)
end
