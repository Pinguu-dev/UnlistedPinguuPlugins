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
for k, v in pairs({ toast = true, guard = 15 }) do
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

local function draw_coinflow()
    if not in_game then return end
    local p, now = core.render.painter(), core.get_update_time()
    local th = core.ui.theme()
    Pen.theme = th
    local w, h = p:size()
    if #toasts > 0 then toast(p, h / 1080, w, th, now) end
    if not Dealer.open then return end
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

function on_render()
    if not in_game then return end
    -- SDK 36: the exchange is now composed above default-depth game shapes.
    -- This replacement interface must be in front of native game windows.
    local set_depth = core.render.set_depth
    if type(set_depth) ~= "function" then
        draw_coinflow()
        return
    end
    set_depth("top")
    local ok, err = pcall(draw_coinflow)
    set_depth() -- restore default depth even after an early return or error
    if not ok then error(err, 0) end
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
    if changed then set(id, value) end
end

function on_workspace()
    kit.heading("Coinflow", { icon = "coins" })
    kit.columns({ 2, 1 }, function(i)
        if i == 1 then
            kit.card("Your last trades", function()
                local list = Dealer.history
                if #list == 0 then
                    kit.empty("coins", "No trades yet", "Open the Currency Exchange in game and press Open Coinflow at the top.")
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
