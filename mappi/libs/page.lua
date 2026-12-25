local Engine = require("engine")

local kit = core.ui.kit
local Page = {}

local NOTE_MS = 12000
local STATUS = {
    pending = { "Waiting", "clock" }, active = { "In progress", "play" }, bought = { "Bought", "circle-check" },
    skipped = { "Skipped", "circle-x" }, unclear = { "Check this", "circle-alert" },
}

local cfg, save, clear_history = nil, nil, nil

function Page.setup(config, on_change, on_clear)
    cfg, save, clear_history = config, on_change, on_clear
end

local function tint(status)
    local th = core.ui.theme()
    if status == "bought" then return th.success end
    if status == "unclear" then return th.warning end
    if status == "active" then return th.accent end
    return th.muted
end

local function div(n)
    return string.format("%.2f", n) .. " div"
end

local function set(key, value)
    cfg[key] = value
    save()
end

local function cart_card()
    kit.card("Shopping list", function()
        if #Engine.cart == 0 then
            kit.empty("shopping-cart", "Nothing picked", "Search in the game's market, then click items in the Mappi panel beside it.")
            return
        end
        local rows = {}
        for i, e in ipairs(Engine.cart) do
            local s = STATUS[e.status]
            rows[i] = { key = e.id, title = e.title, icon = s[2], detail = e.price.text .. "  ·  " .. (e.why or s[1]), muted = e.status == "skipped", tooltip = "Sold by " .. e.seller }
        end
        local ev = kit.sortable("cart", rows, { removable = Engine.run == nil, drag = Engine.run == nil })
        if ev and ev.kind == "move" then
            table.insert(Engine.cart, ev.to, table.remove(Engine.cart, ev.from))
        elseif ev and ev.kind == "remove" then
            Engine.remove(ev.index)
        end
        kit.space(8)
        local run = Engine.run
        if run then
            if run.phase == "confirm" then
                if kit.button("Buy for " .. run.entry.price.text, { kind = "primary", icon = "check" }) then Engine.confirm() end
                kit.same_line()
            end
            if kit.button("Stop", { kind = "danger", icon = "x" }) then Engine.stop() end
            kit.same_line()
            kit.text(run.text, { muted = true })
        else
            local n = Engine.pending()
            if n > 0 then
                if kit.button((cfg.auto and "Auto-buy " or "Buy ") .. n .. (n == 1 and " item" or " items"), { kind = "primary", icon = "shopping-cart" }) then Engine.start() end
                kit.same_line()
            end
            if kit.button("Clear list", { kind = "secondary", icon = "trash-2" }) then Engine.clear() end
        end
    end)
end

local function options_card()
    kit.card("Buying", function()
        local ch, v = kit.toggle("Buy without asking", cfg.auto)
        if ch then set("auto", v) end
        kit.reveal("limits", cfg.auto, function()
            kit.field("Highest price per item", function()
                local c, n = kit.number("max_each", cfg.max_each, { min = 0, max = 100000, step = 0.1, decimals = 2, unit = "div" })
                if c then set("max_each", n) end
            end)
            kit.field("Budget", function()
                local c, n = kit.number("budget", cfg.budget, { min = 0, max = 1000000, step = 1, decimals = 2, unit = "div" })
                if c then set("budget", n) end
            end, { detail = "Until you reset what was spent" })
            if cfg.max_each <= 0 or cfg.budget <= 0 then kit.callout("info", "Set both limits to start automatic buying.") end
        end)
        ch, v = kit.toggle("Panel beside the market", cfg.panel)
        if ch then set("panel", v) end
        kit.space(6)
        kit.kv("Spent since start", div(Engine.spent))
        if Engine.spent > 0 and kit.button("Reset spent", { kind = "ghost", icon = "refresh-cw" }) then Engine.reset_spent() end
        if cfg.pos and kit.button("Reset panel position", { kind = "ghost", icon = "move" }) then set("pos", nil) end
    end)
end

local function history_card()
    kit.card("History", function()
        local list = Engine.history
        if #list == 0 then
            kit.empty("clock", "No purchases yet")
            return
        end
        kit.list("history", #list, function(i)
            local h = list[i]
            return { title = h.title, detail = h.price .. "  ·  " .. (h.why or STATUS[h.status][1]), icon = STATUS[h.status][2], icon_color = tint(h.status) }
        end, { fill = true })
        if kit.button("Clear history", { kind = "ghost", icon = "trash-2" }) then clear_history() end
    end)
end

function Page.draw()
    kit.heading("Mappi", { icon = "shopping-cart" })
    local note = Engine.note
    if note and core.get_update_time() - note.at < NOTE_MS then
        kit.callout(note.kind, note.text)
        kit.space(6)
    end
    kit.columns({ 3, 2 }, function(i)
        if i == 1 then
            cart_card()
        else
            options_card()
            history_card()
        end
    end)
end

return Page
