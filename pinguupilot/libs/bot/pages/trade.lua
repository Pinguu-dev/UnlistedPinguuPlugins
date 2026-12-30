local Bot = require("bot.init")
local Store = require("bot.store")
local Editor = require("bot.ruleeditor")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local Nav = require("nav")
local kit = require("kit")

local P = {}

local LOOKS = {
    vendor = { title = "Sell to a vendor", picture = "gold", icon = "coins", long = "Sells what you do not need to a vendor in town or in your hideout, for gold." },
    merchant = { title = "Your Merchant's Tab", picture = "divine", icon = "store", long = "Puts items up for sale to other players and collects what you earned. Only in your own hideout." },
    exchange = { title = "Currency Exchange", picture = "exalted", icon = "arrow-left-right", long = "Sells spare currency and buys what runs low, at the market price." },
}

local open = "vendor"
local lists = { vendor = 1, merchant = 1 }

local function two_lists(id, names, all)
    local ch, v = kit.segmented(id .. "_view", { names[1] .. " (" .. #all[1] .. ")", names[2] .. " (" .. #all[2] .. ")" }, lists[id])
    if ch then lists[id] = v end
    return lists[id]
end

local function draw_vendor()
    local vm = Store.module("vendor")
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            kit.card("What is sold?", function()
                if two_lists("vendor", { "Sell these", "Never sell these" }, { vm.rules, vm.ignore }) == 1 then
                    kit.text("Everything that fits a rule is sold, also from your own bag.", { muted = true })
                    Editor.list("vendor_rules", vm.rules)
                else
                    kit.text("These items are always kept, even when they fit a rule under \"Sell these\".", { muted = true })
                    Editor.list("vendor_ignore", vm.ignore)
                end
            end)
            return
        end
        Parts.module(Bot.by_id.vendor, LOOKS.vendor)
        kit.card("Good to know", function()
            Parts.link("Waystones you do not run", "Choose there if they are sold too", "waystones")
            Parts.link("Protect an item", "Lock its slot and it is never sold", "stash", nil, { icon = "lock" })
        end)
    end)
end

local function price_editor(rule)
    kit.section("Price")
    W.number(rule, "price", "Price", { min = 0, max = 100000, decimals = 2, step = 1 })
    W.segmented(rule, "currency", "Currency", { "divine", "exalted", "chaos", "annul" })
    W.toggle(rule, "fixed", "Never lower this price")
    kit.section("Tabs")
    W.toggle(rule, "any_stash", "Take from every stash tab")
    kit.reveal("from_tabs", rule.any_stash ~= true, function() W.tabs(rule, "stash_tabs", "Only from these", nil, "No tab") end)
    W.toggle(rule, "any_merchant", "Put into every Merchant's Tab")
    kit.reveal("merchant_tabs", rule.any_merchant ~= true, function() W.text(rule, "merchant_tabs", "Only into these", "Names with commas between them") end)
end

local function price_text(rule)
    if not rule.price or rule.price == 0 then return "No price yet" end
    if not rule.any_stash and (rule.stash_tabs or "") == "" then return "No stash tab yet" end
    if not rule.any_merchant and (rule.merchant_tabs or "") == "" then return "No Merchant's Tab yet" end
    return string.format("%g %s", rule.price, tostring(rule.currency or "exalted"))
end

local function draw_merchant()
    local mm = Store.module("merchant")
    local m = Bot.by_id.merchant
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            kit.card("What is put up for sale?", function()
                if two_lists("merchant", { "Sell these", "Never sell these" }, { mm.rules, mm.ignore }) == 1 then
                    kit.text("Add a rule for each kind of item and give it a price.", { muted = true })
                    Editor.list("merchant_rules", mm.rules, nil, { extra = price_editor, state = price_text })
                else
                    kit.text("These items are never put up for sale.", { muted = true })
                    Editor.list("merchant_ignore", mm.ignore)
                end
            end)
            return
        end
        Parts.module(m, LOOKS.merchant)
        kit.reveal("price_drops", Bot.enabled(m) and mm.reprice == true, function()
            kit.card("How prices drop", function() m.price_settings(mm, W) end)
        end)
    end)
end

local function draw_exchange()
    local xm = Store.module("exchange")
    local m = Bot.by_id.exchange
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            kit.card("What is traded?", function() m.item_list(xm) end)
            return
        end
        Parts.module(m, LOOKS.exchange)
        kit.card("When is a trade worth it?", function() m.worth_settings(xm, W) end)
        kit.card("Currency without a known price", function() m.price_settings(xm, W) end)
    end)
end

local VIEWS = {
    { id = "vendor", title = "Vendor", draw = draw_vendor },
    { id = "merchant", title = "Merchant's Tab", draw = draw_merchant },
    { id = "exchange", title = "Currency Exchange", draw = draw_exchange },
}

function P.areas()
    local out = {}
    for i, v in ipairs(VIEWS) do out[i] = { name = v.title, part = v.id, draw = v.draw } end
    return out
end

function P.draw()
    local view
    open, view = Parts.views("trade", VIEWS, Nav.part("trade") or open)
    view.draw()
end

return P
