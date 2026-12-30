local D = require("draw")
local Bot = require("bot.init")
local Store = require("bot.store")
local Items = require("bot.items")
local Favours = require("bot.favours")
local King = require("bot.king")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local Editor = require("bot.ruleeditor")

local S = {}

local kit = require("kit")
local faded = D.faded

local OMENS = "SELECT b.Id AS Id, b.Name AS Name, v.DDSFile AS Art FROM gd_BaseItemTypes b LEFT JOIN gd_ItemVisualIdentity v ON v._row = b.ItemVisualIdentity WHERE b.Name LIKE 'Omen of %'"
local UNIQUES = "SELECT w.Text2 AS Name, v.DDSFile AS Art FROM gd_UniqueStashLayout u JOIN gd_Words w ON w._row = u.WordsKey LEFT JOIN gd_ItemVisualIdentity v ON v._row = u.ItemVisualIdentityKey"
local PRICE_BUDGET_S = 0.0008
local ROWS = 11
local STEP_H = 52
local FILTERS = { "All", "Omens", "Uniques", "My choices" }
local PICKS = { "auto", "first", "no_defer", "never" }
local PICK_NAMES = { "Automatic", "Buy first", "Automatic, but never defer", "Never buy" }
local PICK_TAGS = { first = "Buy first", no_defer = "No deferring", never = "Never" }
local WHICH = { "Everything it wants", "Only what I buy first" }
local ORDERS = { "Buy everything, then reroll", "Buy my first picks, then reroll", "Reroll first, then buy" }

local catalog = nil
local known = {}
local priced, revision = 0, nil
local query, filter, chosen = "", 1, nil
local shown, shown_key = {}, nil
local list_page = 1

local function query_rows(sql)
    local ok, rows = pcall(core.data.sql, sql)
    return ok and type(rows) == "table" and rows or {}
end

local function add(name, kind, art, id)
    if type(name) ~= "string" or name == "" or known[name] then return end
    local row = { name = name, kind = kind, art = art, id = id }
    known[name] = row
    catalog[#catalog + 1] = row
end

local function by_name(a, b)
    return a.name < b.name
end

local function dearest(a, b)
    if (a.ex or 0) ~= (b.ex or 0) then return (a.ex or 0) > (b.ex or 0) end
    return a.name < b.name
end

local function build(mc)
    if not catalog then
        catalog = {}
        for _, r in ipairs(query_rows(OMENS)) do add(r.Name, "omen", r.Art, r.Id) end
        for _, r in ipairs(query_rows(UNIQUES)) do add(r.Name, "unique", r.Art) end
        table.sort(catalog, by_name)
    end
    local before = #catalog
    for name in pairs(Favours.seen()) do add(name, "other") end
    for name in pairs(mc.picks) do add(name, "other") end
    if #catalog ~= before then priced = math.min(priced, before) end
end

local function price(row)
    local ok, p = pcall(core.economy.get_price, row.id or row.name)
    row.ex = ok and type(p) == "table" and tonumber(p.exalted) or nil
    row.div = row.ex and tonumber(p.divine) or nil
end

local function update_prices()
    local ok, rev = pcall(core.economy.get_price_revision)
    rev = ok and rev or 0
    if rev ~= revision then revision, priced = rev, 0 end
    if priced >= #catalog then return end
    local start = os.clock()
    while priced < #catalog and os.clock() - start < PRICE_BUDGET_S do
        priced += 1
        price(catalog[priced])
    end
    if priced >= #catalog then
        table.sort(catalog, dearest)
        shown_key = nil
    end
end

local function fits(row, mc, text)
    if filter == 2 and row.kind ~= "omen" or filter == 3 and row.kind ~= "unique" then return false end
    if filter == 4 and mc.picks[row.name] == nil then return false end
    return text == "" or row.name:lower():find(text, 1, true) ~= nil
end

local function update_shown(mc)
    local key = query .. "|" .. filter .. "|" .. #catalog .. "|" .. Store.changes
    if key == shown_key then return end
    local text = query:lower()
    shown = {}
    for _, row in ipairs(catalog) do
        if fits(row, mc, text) then shown[#shown + 1] = row end
    end
    if #shown == 0 and #text >= 3 and filter == 1 then
        for _, name in ipairs(Items.find_bases(query, ROWS)) do
            shown[#shown + 1] = known[name] or { name = name, kind = "other", art = Items.base_art(name) }
        end
    end
    shown_key = key
end

local function money(row)
    if not row.ex then return "no price" end
    if (row.div or 0) >= 1 then return string.format("%.1f div", row.div) end
    return string.format(row.ex >= 10 and "%.0f ex" or "%.1f ex", row.ex)
end

local function tag_color(theme, pick)
    return pick == "never" and theme.error or pick == "first" and theme.success or theme.warning
end

local function set_pick(mc, name, pick)
    mc.picks[name] = pick ~= "auto" and pick or nil
    Store.touch()
end

local function draw_choice(mc)
    if not chosen then
        kit.text("Click an item: buy it first, never buy it or let the bot decide.", { muted = true })
        return
    end
    kit.field(chosen, function()
        local index = table.find(PICKS, mc.picks[chosen] or "auto") or 1
        local ch, i = kit.dropdown("favour_pick", PICK_NAMES, index)
        if ch then set_pick(mc, chosen, PICKS[i]) end
    end, { detail = "Automatic = as set on the left" })
end

local function draw_items(mc)
    if kit.running() then return end
    build(mc)
    update_prices()
    local theme = core.ui.theme()
    local fch, f = kit.segmented("favour_filter", FILTERS, filter)
    if fch then filter, list_page = f, 1 end
    local ch, q = kit.input("favour_search", query, { hint = "Search, e.g. Annulment" })
    if ch then query, list_page = q, 1 end
    update_shown(mc)
    draw_choice(mc)
    if #shown == 0 then
        kit.text(filter == 4 and "You have not chosen anything yet, so everything is automatic." or "Nothing found.", { muted = true })
        return
    end
    local seen = Favours.seen()
    local pages = math.ceil(#shown / ROWS)
    list_page = math.min(list_page, pages)
    local first = (list_page - 1) * ROWS
    for i = first + 1, math.min(#shown, first + ROWS) do
        local row = shown[i]
        local pick = mc.picks[row.name]
        local detail = money(row)
        if seen[row.name] then detail = seen[row.name] .. " tribute   " .. detail end
        if pick then detail = PICK_TAGS[pick] .. "   " .. detail end
        local look = { detail = detail, image = row.art, icon = "gem", dot = pick and tag_color(theme, pick) or nil, selected = row.name == chosen }
        if kit.item("favour_" .. row.name, row.name, look) then chosen = row.name end
    end
    if pages > 1 then
        local pch, page = kit.pager("favour_pages", list_page, pages)
        if pch then list_page = page end
    end
end

local function which_index(mc)
    if mc.defer_filter == "All" then return 1 end
    if mc.defer_filter == "Only Priority" then return 2 end
    return Bot.by_id.ritual.any_first(mc) and 2 or 1
end

local function order_index(mc)
    if mc.only_buy_after_rerolls then return 3 end
    if mc.reroll_after == "Loot Rules" or not Bot.by_id.ritual.any_first(mc) then return 1 end
    return 2
end

function S.set_order(mc, i)
    mc.only_buy_after_rerolls = i == 3
    mc.reroll_after = i == 2 and "Priority Rules" or "Loot Rules"
end

function S.value_rule(mc)
    for i, rule in ipairs(mc.ignore_rules or {}) do
        local scope = next(rule.classes or {}) ~= nil or next(rule.bases or {}) ~= nil
        local c = #(rule.conds or {}) == 1 and rule.conds[1]
        if rule.enabled ~= false and (rule.all or not scope) and c and c.field == "value" and c.op == "<=" and tonumber(c.value) then
            return i, tonumber(c.value)
        end
    end
    return nil
end

local function ex(v)
    return string.format(v % 1 == 0 and "%d ex" or "%.1f ex", v)
end

function S.summary(mc)
    local parts = {}
    local _, limit = S.value_rule(mc)
    local from = math.max(tonumber(mc.min_value) or 0, limit or 0)
    if mc.use_loot_rules ~= false then
        parts[1] = from > 0 and "Buys favours worth " .. ex(from) .. " or more" or "Buys everything your loot rules like"
    else
        parts[1] = "Buys only what you choose to buy first"
    end
    if mc.defer then
        local at = math.max(from, tonumber(mc.defer_min) or 0)
        if which_index(mc) == 2 then
            parts[#parts + 1] = "defers only what you buy first"
        else
            parts[#parts + 1] = at > 0 and "defers from " .. ex(at) or "defers what is too expensive"
        end
    else
        parts[#parts + 1] = "never defers"
    end
    parts[#parts + 1] = mc.reroll and "rerolls" or "never rerolls"
    if mc.spend_rest then parts[#parts + 1] = "spends the rest from " .. ex(tonumber(mc.rest_min) or 0) end
    if mc.king then parts[#parts + 1] = "gives what is left to the King" end
    return table.concat(parts, ", ") .. "."
end

local function draw_value_rule(mc)
    local index, limit = S.value_rule(mc)
    if not index then return end
    kit.callout("info", "Your own rule also skips everything up to " .. ex(limit) .. ".")
    if kit.button("Use " .. ex(limit) .. " as the minimum instead", { kind = "secondary", icon = W.icon("check") }) then
        mc.min_value = math.max(tonumber(mc.min_value) or 0, limit)
        table.remove(mc.ignore_rules, index)
        Store.touch()
    end
end

local function step(theme, mc, n, key, title, text, always)
    if kit.running() then return W.toggle(mc, key, title, text) end
    local on = always or mc[key] == true
    local clicked = false
    kit.canvas(nil, STEP_H, function(p)
        local w, h = p:size()
        local over, hit = p:hit(0, 0, w, h)
        clicked = hit and not always
        p:rect(0, 0, w, h, {
            color = on and faded(theme.accent, over and not always and 40 or 24) or over and faded(theme.muted, 30) or { 0, 0, 0, 40 }, rounding = 10,
            border = on and faded(theme.accent, 110) or faded(theme.muted, 40), border_width = 1,
        })
        p:circle(26, h / 2, 13, { color = on and faded(theme.accent, 60) or faded(theme.muted, 40) })
        p:text(26, h / 2 - 9, tostring(n), { size = 13, font = "bold", color = on and theme.accent or theme.muted, align = "center" })
        local right = w - 58
        if always then
            p:text(w - 14, h / 2 - 8, "Always on", { size = 12, color = theme.accent, align = "right" })
            right = w - 84
        else
            D.switch(p, w - 48, h / 2 - 9, on, theme)
        end
        p:text(52, 8, D.fit(p, title, right - 52, { size = 14, font = "semibold" }), { size = 14, font = "semibold", color = on and theme.text or theme.text2 })
        p:text(52, 28, D.fit(p, text, right - 52, { size = 12 }), { size = 12, color = theme.muted })
    end)
    if clicked then
        mc[key] = not on
        Store.touch()
    end
end

local function fine_tuning(mc, king)
    kit.reveal("shop_tune_buy", not king, function()
        kit.section("Buy")
        W.toggle(mc, "use_prices", "Get the most value", "Off = highest tribute cost first")
    end)
    kit.section("Defer")
    kit.reveal("shop_tune_defer", not king, function()
        kit.field("Which favours", function()
            local ch, i = kit.dropdown("shop_which", WHICH, which_index(mc))
            if ch then
                mc.defer_filter = i == 1 and "All" or "Only Priority"
                Store.touch()
            end
        end)
        W.toggle(mc, "optimized_defer", "Save up for my first picks", "When you cannot buy all of them")
    end)
    kit.reveal("shop_defer_all", king or which_index(mc) == 1, function()
        W.number(mc, "defer_min", "Defer from", { min = 0, max = 100000, unit = "ex", detail = "0 = same as for buying" })
        W.number(mc, "defer_max", "At most", { min = 0, max = 50, unit = "items", detail = "0 = no limit" })
    end)
    kit.section("Reroll")
    W.number(mc, "reroll_min", "Only with at least", { min = 0, max = 100000, step = 100, unit = "tribute", detail = "One reroll costs about 700" })
    kit.reveal("shop_tune_order", not king, function()
        kit.field("Order", function()
            local ch, i = kit.dropdown("shop_order", ORDERS, order_index(mc))
            if ch then
                S.set_order(mc, i)
                Store.touch()
            end
        end)
    end)
end

local function draw_steps(theme, mc, king)
    step(theme, mc, 1, "use_loot_rules", "Buy good favours", "What your loot rules like", king)
    kit.reveal("shop_buy", king or mc.use_loot_rules ~= false, function()
        W.number(mc, "min_value", "Worth at least", { min = 0, max = 100000, unit = "ex", detail = "0 = no limit" })
        draw_value_rule(mc)
    end)
    step(theme, mc, 2, "defer", "Defer what is too expensive", "Pay a little now, it comes back cheaper", king)
    step(theme, mc, 3, "reroll", "Reroll for new favours", "Keeps enough tribute for your items", king)
    step(theme, mc, 4, "spend_rest", "Buy cheaper favours too", "With the tribute that is left")
    kit.reveal("shop_rest", mc.spend_rest == true, function()
        W.number(mc, "rest_min", "Cheaper ones from", { min = 0, max = 100000, decimals = 1, unit = "ex", detail = "Your loot rules do not count here" })
    end)
    kit.reveal("shop_king", not king, function()
        step(theme, mc, 5, "king", "Give the rest to the King", "For An Audience with the King")
    end)
    kit.space(2)
end

local function king_card()
    local s = King.settings()
    kit.card("Head of the King", function()
        kit.text("This goal is active. It buys, defers and rerolls by itself.", { muted = true })
        W.toggle(s, "save_up", "Buy only on the last map", "Until then it only defers")
        W.toggle(s, "omens_first", "Omens first", "From your minimum value")
        W.toggle(s, "offer_king", "Offer the rest to the King", "Fills the bar for the next Audience")
    end)
end

local function draw_rules(mc)
    local n = #mc.priority_rules + #mc.ignore_rules
    Parts.more("ritual_rules", n > 0 and "Own rules (" .. n .. ")" or "Own rules", function()
        Editor.list("ritual_priority", mc.priority_rules, "Buy these first")
        Editor.list("ritual_ignore", mc.ignore_rules, "Never buy")
    end)
end

function S.draw(theme)
    local mc = Store.module("ritual")
    local king = King.active()
    if mc.enabled == false and not king then
        kit.callout("warning", "Ritual is turned off, so the bot buys nothing here.")
        if kit.button("Turn it on", { kind = "primary" }) then
            mc.enabled = true
            Store.touch()
        end
    end
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.reveal("shop_king_card", king, king_card)
            kit.card("How is your tribute spent?", function()
                if not king then kit.text(S.summary(mc), { muted = true }) end
                draw_steps(theme, mc, king)
                Parts.more("ritual_tuning", "Fine tuning", function() fine_tuning(mc, king) end)
                draw_rules(mc)
            end)
            return
        end
        kit.card("Your wish list", function() draw_items(mc) end)
    end)
    Favours.card(4, true)
end

return S
