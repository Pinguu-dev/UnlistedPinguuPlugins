local Bot = require("bot.init")
local Store = require("bot.store")
local Rules = require("bot.rules")
local Items = require("bot.items")
local Editor = require("bot.ruleeditor")
local W = require("bot.widgets")
local D = require("draw")
local Parts = require("bot.parts")
local Lock = require("bot.baglock")

local T = {}

local kit = require("kit")
local faded = D.faded

local INV_COLS, INV_ROWS = 12, 5
local INV_REFRESH_MS = 500
local RARITY_COLORS = {
    normal = { 200, 200, 200, 255 }, magic = { 136, 136, 255, 255 }, rare = { 255, 255, 119, 255 }, unique = { 200, 110, 50, 255 },
}
local JOBS = {
    { id = "stash", title = "Stash", picture = "chest", icon = "package", text = "Puts everything into your stash" },
    { id = "vendor", title = "Sell to NPC", picture = "gold", icon = "coins", text = "Sells junk for gold" },
    { id = "merchant", title = "Merchant's Tab", picture = "divine", icon = "store", text = "Lists items for other players", long = "Takes items from your stash, lists them in your Merchant's Tab, lowers their prices over time and collects what you earned. Only in your own hideout." },
    { id = "exchange", title = "Exchange", picture = "exalted", icon = "arrow-left-right", text = "Trades currency" , long = "Trades your currency on the Currency Exchange." },
    { id = "guildrestock", title = "Guild stash", picture = "wisdom", icon = "boxes", text = "Refills you from the guild" },
    { id = "reforge", title = "Reforge", picture = "waystone", icon = "hammer", text = "3 spare waystones into 1", long = "Takes spare waystones and tablets out of your stash, three of the same kind at a time, and turns them into a new one at the Reforging Bench." },
}

local selected = "stash"
local views = { vendor = 1, merchant = 1 }
local inv = { at = -math.huge, rows = nil, sel = nil, view = 1 }

local function inventory_rows()
    local now = core.get_update_time()
    if now - inv.at < INV_REFRESH_MS then return inv.rows end
    inv.at = now
    local ok, rows = pcall(core.inventory.get_items, "main")
    inv.rows = ok and type(rows) == "table" and rows or nil
    if inv.rows then
        table.sort(inv.rows, function(a, b)
            if (a.y or 0) ~= (b.y or 0) then return (a.y or 0) < (b.y or 0) end
            return (a.x or 0) < (b.x or 0)
        end)
    end
    return inv.rows
end

local function short_number(v)
    return string.format(v >= 100 and "%.0f" or "%.1f", v)
end

local function inventory_grid(rows, chosen, locking)
    local th = core.ui.theme()
    local cell = math.max(24, math.min(52, math.floor((kit.width() or 480) / INV_COLS)))
    kit.canvas(cell * INV_COLS, cell * INV_ROWS, function(p)
        for y = 0, INV_ROWS - 1 do
            for x = 0, INV_COLS - 1 do
                p:rect(x * cell + 1, y * cell + 1, cell - 2, cell - 2, { color = faded(th.raised, 110), rounding = 4, border = faded(th.muted, 45), border_width = 1 })
            end
        end
        local taken = {}
        for _, row in ipairs(rows) do
            if row.x and row.y then
                local x, y = row.x * cell + 1, row.y * cell + 1
                local w, h = (row.w or 1) * cell - 2, (row.h or 1) * cell - 2
                local color = RARITY_COLORS[tostring(row.rarity or "normal")] or RARITY_COLORS.normal
                local over, clicked = p:hit(x, y, w, h)
                local on = chosen ~= nil and row.item_id == chosen.item_id
                p:rect(x, y, w, h, {
                    color = faded(color, (on or over) and 60 or 28), rounding = 4,
                    border = on and th.accent or faded(color, over and 230 or 110), border_width = on and 2 or 1,
                })
                local art = Items.icon(row)
                if art then p:image(x + 3, y + 3, art, { width = w - 6, height = h - 6 }) end
                if (row.stack or 1) > 1 then p:text(x + 4, y + 2, tostring(row.stack), { size = 12, font = "semibold", color = th.text, shadow = true }) end
                local ex = Items.value_ex(row)
                if ex and ex >= 0.1 then
                    p:text(x + w - 3, y + h - 15, short_number(ex) .. " ex", { size = 11, font = "semibold", color = th.text, align = "right", shadow = true })
                end
                for cx = row.x, row.x + (row.w or 1) - 1 do
                    for cy = row.y, row.y + (row.h or 1) - 1 do taken[cx .. "," .. cy] = true end
                end
                if Lock.is_locked(row) then
                    p:rect(x, y, w, h, { color = faded(th.ink, 120), rounding = 4, border = th.warning, border_width = 1 })
                    p:icon(x + w / 2 - 9, y + h / 2 - 9, "lock", { size = 18, color = th.warning })
                end
                if clicked and locking then
                    Lock.toggle(row)
                elseif clicked then
                    inv.sel = row.item_id
                end
            end
        end
        for cy = 0, INV_ROWS - 1 do
            for cx = 0, INV_COLS - 1 do
                if not taken[cx .. "," .. cy] then
                    local x, y = cx * cell + 1, cy * cell + 1
                    if Lock.cell_locked(cx, cy) then p:icon(x + cell / 2 - 9, y + cell / 2 - 9, "lock", { size = 16, color = faded(th.warning, 190) }) end
                    if locking then
                        local over, clicked = p:hit(x, y, cell - 2, cell - 2)
                        if over then p:rect(x, y, cell - 2, cell - 2, { rounding = 4, border = th.warning, border_width = 1 }) end
                        if clicked then Lock.toggle({ x = cx, y = cy }) end
                    end
                end
            end
        end
    end)
end

local function add_item_rule(list, rule)
    rule.key = "stash_rules_item_" .. (#list + 1) .. "_" .. math.floor(core.get_update_time())
    table.insert(list, 1, rule)
    Editor.open("stash_rules", rule.key)
    Store.touch()
end

local function item_details(row, list)
    local item = Items.normalize(row, false)
    local rarity = tostring(row.rarity or "normal")
    kit.text(tostring(item.name or item.base or "?"), { color = RARITY_COLORS[rarity] })
    kit.text((rarity:gsub("^%l", string.upper)) .. "  " .. (row.class and Editor.class_name(row.class) or ""), { muted = true })
    local rule = Rules.first(list, item)
    local stays = require("bot.modules.stash").stays(Store.module("stash"), row)
    local tab = rule and rule.tabs and rule.tabs ~= "" and rule.tabs or "dump tabs"
    kit.kv("Goes to", stays and "stays in your bag" or tab)
    kit.kv("Because", stays or rule and Editor.title(rule) or "no rule fits")
    local ex = Items.value_ex(row)
    kit.kv("Worth", ex and short_number(ex) .. " ex" or "no price")
    local locked = Lock.is_locked(row)
    if kit.button(locked and "Unlock this slot" or "Lock this slot", { kind = "secondary", icon = "lock" }) then Lock.toggle(row) end
    if item.base then
        kit.same_line()
        local kept = Lock.keeps(item.base, row.name)
        if kit.button(kept and "Stash it again" or "Never stash this item", { kind = "secondary", icon = "package" }) then
            Lock.set_kept(item.base, not kept)
            if kept and row.name then Lock.set_kept(tostring(row.name), false) end
        end
    end
    if row.class and kit.button("Rule for all of this kind", { kind = "primary", icon = "plus" }) then
        add_item_rule(list, Rules.rule({ row.class }, {}, {}, { tabs = "" }))
    end
    if item.base then
        if row.class then kit.same_line() end
        if kit.button("Rule for this item", { kind = "secondary", icon = "plus" }) then
            add_item_rule(list, Rules.rule({}, { item.base }, {}, { tabs = "" }))
        end
    end
    Parts.more("item", "All details", function()
        kit.kv("Base", tostring(item.base or "?"))
        if row.ilvl then kit.kv("Item level", row.ilvl) end
        if item.tier or row.tier then kit.kv("Waystone tier", item.tier or row.tier) end
        if (row.max_stack or 1) > 1 or item.stack > 1 then kit.kv("Stack", item.stack) end
        kit.kv("Size", item.width .. " x " .. item.height)
        kit.kv("Identified", item.identified and "yes" or "no")
        kit.kv("Corrupted", item.corrupted and "yes" or "no")
        for _, m in ipairs(row.mods or {}) do
            for _, line in ipairs(Items.mod_lines(m)) do
                kit.text(tostring(line) .. (m.implicit and "  (implicit)" or m.name and "  (" .. m.name .. ")" or ""), { muted = true })
            end
        end
    end)
end

local function inventory_card(list)
    kit.card("Your inventory", function()
        core.imgui.push_id("inventory_view")
        local rows = inventory_rows()
        local ch, view = kit.segmented("bag_view", { "Where does it go?", "Lock slots" }, inv.view)
        if ch then inv.view = view end
        if inv.view == 2 then
            kit.text("Click an item or an empty slot. Whatever lies in a locked slot is never stashed, sold or reforged.", { muted = true })
            inventory_grid(rows or {}, nil, true)
        elseif not rows then
            kit.text("Your inventory shows up here once you are in the game.", { muted = true })
        elseif #rows == 0 then
            kit.text("Your inventory is empty.", { muted = true })
        else
            local chosen = rows[1]
            for _, row in ipairs(rows) do
                if row.item_id == inv.sel then chosen = row end
            end
            kit.columns({ 3, 2 }, function(i)
                if i == 1 then
                    kit.text("Click an item to see which tab it goes to.", { muted = true })
                    inventory_grid(rows, chosen)
                else
                    item_details(chosen, list)
                end
            end)
        end
        core.imgui.pop_id()
    end)
end

local function draw_stash(sm)
    inventory_card(sm.rules)
    kit.columns({ 2, 1 }, function(col)
        if col == 1 then
            kit.card("What goes where", function()
                kit.text("The first rule that fits decides. Everything else goes to the dump tabs.", { muted = true })
                Editor.list("stash_rules", sm.rules, nil, { tabs = true })
            end)
            return
        end
        kit.card("Stashing", function()
            W.toggle(sm, "enabled", "Stash after every map")
            W.tabs(sm, "dump_tabs", "Dump tabs", "For everything without a rule")
            W.tabs(sm, "currency_tabs", "Currency tabs", nil, "Dump tabs")
            W.toggle(sm, "any_tab", "Use other tabs when full")
            W.toggle(sm, "identify", "Identify first", "With Scrolls of Wisdom")
            if #W.stash_tabs() == 0 then kit.callout("info", "Open your stash once in the game, then you can pick your tabs here.") end
        end)
        kit.card("What stays with you", function()
            W.number(sm, "keep_waystones", "Waystones", { min = 0, max = 60 })
            W.number(sm, "keep_tablets", "Tablets", { min = 0, max = 60 })
            W.text(sm, "keep_text", "Also keep", "Item names with commas between them")
        end)
        kit.card("Locked slots", function()
            local n = Lock.count()
            kit.kv("Locked", n == 0 and "none" or n .. " of " .. INV_COLS * INV_ROWS)
            W.cfg_key(sm, "lock_key", "Lock key", "Locks the slot under the mouse in the open inventory")
            W.toggle(sm, "lock_icons", "Show locks in the game")
            if n > 0 and kit.button("Unlock all", { kind = "ghost", icon = "x" }) then Lock.clear() end
        end)
    end)
end

local function two_lists(id, names, lists, draw)
    local ch, v = kit.segmented(id .. "_view", { names[1] .. " (" .. #lists[1] .. ")", names[2] .. " (" .. #lists[2] .. ")" }, views[id])
    if ch then views[id] = v end
    draw(views[id])
end

local function draw_vendor(look)
    local vm = Store.module("vendor")
    kit.columns({ 2, 1 }, function(col)
        if col == 1 then
            kit.card("What it sells", function()
                kit.callout("warning", "Everything that fits a sell rule is sold, also from your own inventory.")
                two_lists("vendor", { "Sell", "Never sell" }, { vm.rules, vm.ignore }, function(v)
                    if v == 1 then Editor.list("vendor_rules", vm.rules) else Editor.list("vendor_ignore", vm.ignore) end
                end)
            end)
        elseif Bot.by_id.vendor then
            Parts.module(Bot.by_id.vendor, look)
        end
    end)
end

local function price_editor(rule)
    kit.section("Price")
    W.number(rule, "price", "Price", { min = 0, max = 100000, decimals = 2, step = 1 })
    W.segmented(rule, "currency", "Currency", { "divine", "exalted", "chaos", "annul" })
    W.toggle(rule, "fixed", "Never lower it")
    W.toggle(rule, "any_stash", "From any stash tab")
    kit.reveal("from_tabs", rule.any_stash ~= true, function() W.tabs(rule, "stash_tabs", "Only from", nil, "None") end)
    W.toggle(rule, "any_merchant", "Into any merchant tab")
    kit.reveal("merchant_tabs", rule.any_merchant ~= true, function() W.text(rule, "merchant_tabs", "Only into", "Tab names with commas between them") end)
end

local function price_text(rule)
    if not rule.price or rule.price == 0 then return "no price yet" end
    return string.format("%g %s", rule.price, tostring(rule.currency or "exalted"))
end

local function draw_merchant(look)
    local mm = Store.module("merchant")
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("What it lists", function()
                two_lists("merchant", { "List", "Never list" }, { mm.rules, mm.ignore }, function(v)
                    if v == 1 then
                        Editor.list("merchant_rules", mm.rules, nil, { extra = price_editor, state = price_text })
                    else
                        Editor.list("merchant_ignore", mm.ignore)
                    end
                end)
            end)
        elseif Bot.by_id.merchant then
            Parts.module(Bot.by_id.merchant, look)
        end
    end)
end

local function draw_job(job)
    if job.id == "stash" then
        draw_stash(Store.module("stash"))
    elseif job.id == "vendor" then
        draw_vendor(job)
    elseif job.id == "merchant" then
        draw_merchant(job)
    elseif Bot.by_id[job.id] then
        Parts.module(Bot.by_id[job.id], job)
    end
end

function T.areas()
    local out = {}
    for i, job in ipairs(JOBS) do
        out[i] = { name = job.title, draw = function() draw_job(job) end, open = function() selected = job.id end }
    end
    return out
end

function T.draw()
    local tiles, current = {}, nil
    for i, job in ipairs(JOBS) do
        local m = Bot.by_id[job.id]
        if job.id == selected then current = job end
        tiles[i] = { title = job.title, text = job.text, picture = job.picture, icon = job.icon, selected = job.id == selected, on = m ~= nil and Bot.enabled(m) }
    end
    kit.card("What happens between maps?", function()
        local clicked, toggled = Parts.tiles(tiles, { min = 230, height = 68 })
        if clicked then selected = JOBS[clicked].id end
        if toggled and Bot.by_id[JOBS[toggled].id] then
            Parts.set_module(Bot.by_id[JOBS[toggled].id], not tiles[toggled].on)
            selected = JOBS[toggled].id
        end
    end)
    draw_job(current)
end

return T
