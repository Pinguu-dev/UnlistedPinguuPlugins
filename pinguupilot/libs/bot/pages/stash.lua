local Store = require("bot.store")
local Rules = require("bot.rules")
local Items = require("bot.items")
local Editor = require("bot.ruleeditor")
local W = require("bot.widgets")
local D = require("draw")
local Parts = require("bot.parts")
local Lock = require("bot.baglock")
local Pictures = require("bot.pictures")
local King = require("bot.king")
local Farmer = require("bot.expfarmer")
local kit = require("kit")

local P = {}

local faded = D.faded

local COLS, ROWS = Lock.COLS, Lock.ROWS
local INV_REFRESH_MS = 500
local PICTURE = 30
local RARITY_COLORS = {
    normal = { 200, 200, 200, 255 }, magic = { 136, 136, 255, 255 }, rare = { 255, 255, 119, 255 }, unique = { 200, 110, 50, 255 },
}

local inv = { at = -math.huge, rows = nil, sel = nil, view = 1 }
local unknown = { names = nil, by_text = {} }

local function unknown_tabs(text)
    local names = W.stash_tabs()
    if unknown.names ~= names then unknown.names, unknown.by_text = names, {} end
    if unknown.by_text[text] ~= nil then return unknown.by_text[text] or nil end
    local known, missing = {}, {}
    for _, n in ipairs(names) do known[n:lower()] = true end
    for part in text:gmatch("[^,]+") do
        local name = part:gsub("^%s+", ""):gsub("%s+$", "")
        if #names > 0 and name ~= "" and not tonumber(name) and not known[name:lower()] then missing[#missing + 1] = name end
    end
    unknown.by_text[text] = #missing > 0 and table.concat(missing, ", ") or false
    return unknown.by_text[text] or nil
end

local function problem_of(row)
    if row.every and row.t[row.every] == true then return nil end
    local text = row.t[row.key] or ""
    if text == "" then return row.needed end
    local missing = unknown_tabs(text)
    return missing and "Not in your stash right now: " .. missing or nil
end

local function warning_line(theme, text)
    kit.canvas(nil, 18, function(p)
        local w = p:size()
        p:icon(0, 1, W.icon("alert-triangle") or W.icon("triangle-alert") or "info", { size = 14, color = theme.warning })
        p:text(20, 0, D.fit(p, text, w - 22, { size = 12 }), { size = 12, color = theme.warning })
    end)
end

local function tab_row(theme, row)
    local problem = problem_of(row)
    kit.columns({ 1, 12 }, function(col)
        if col == 1 then
            kit.canvas(nil, 46, function(p)
                local _, h = p:size()
                Pictures.draw(p, 0, (h - PICTURE) / 2, PICTURE, row.picture, row.icon, theme.accent)
            end)
            return
        end
        if row.every then
            local every = row.t[row.every] == true
            kit.field(row.label, function()
                local ch, i = kit.segmented(row.label .. "##" .. row.every, { "Every tab", "I choose" }, every and 1 or 2)
                if ch then
                    row.t[row.every] = i == 1
                    Store.touch()
                end
            end, { detail = row.text })
            kit.reveal("every_" .. row.key, not every, function() W.tabs(row.t, row.key, row.chosen) end)
        else
            W.tabs(row.t, row.key, row.label, row.text, row.empty)
        end
        if problem then warning_line(theme, problem) end
    end)
end

local function tabs_card(theme, sm)
    local dm = Store.module("device")
    local king = King.active()
    kit.card("Your stash tabs", function()
        if #W.stash_tabs() == 0 then kit.callout("info", "Open your stash once in the game. Then you can pick your tabs from a list here.") end
        tab_row(theme, { t = dm, key = "waystone_tabs", label = "Waystones", text = "Maps are taken from here", picture = "waystone", icon = "layers", empty = "Every map tab" })
        tab_row(theme, {
            t = dm, key = "tablet_tabs", label = "Tablets", text = "Tablets are taken from here", picture = "tablet", icon = "boxes",
            empty = king and "Tabs for everything else" or "No tab", needed = not king and "Not set: only tablets in your bag are used" or nil,
        })
        tab_row(theme, { t = sm, key = "currency_tabs", label = "Currency", text = "Orbs go here and come from here", picture = "exalted", icon = "coins", empty = "Your currency tab" })
        tab_row(theme, {
            t = sm, key = "dump_tabs", label = "Everything else", text = "Loot without a place of its own", picture = "chest", icon = "package",
            empty = "No tab", needed = sm.any_tab and "Not set: loot goes into any tab with room" or "Not set: this loot stays in your bag",
        })
        kit.section("Only when you use them")
        tab_row(theme, { t = Store.module("omens"), key = "tabs", label = "Omens", text = "New ones are taken from here", picture = "omen", icon = "sparkles", empty = "Every tab" })
        tab_row(theme, {
            t = dm, key = "exp_logbook_tabs", every = "exp_logbook_any", label = "Logbooks", chosen = "Tabs with logbooks", text = "For the Expedition goal", picture = "logbook", icon = "book-open",
            needed = dm.strategy == Farmer.NAME and "Not set: Expeditions stop without a logbook" or nil,
        })
        tab_row(theme, {
            t = dm, key = "exp_saga_tabs", every = "exp_saga_any", label = "Sagas", chosen = "Tabs with Sagas", text = "For the Expedition goal", picture = "book", icon = "book-open",
            needed = dm.strategy == Farmer.NAME and (dm.exp_sagas or "") ~= "" and "Not set: your chosen Sagas are not found" or nil,
        })
        tab_row(theme, { t = Store.module("story"), key = "guide_tabs", label = "Leveling gear", text = "Gear and gems for the story", picture = "gem", icon = "sword", empty = "Every tab" })
    end)
end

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

local function draw_item(p, theme, row, cell, chosen, locking)
    local x, y = row.x * cell + 1, row.y * cell + 1
    local w, h = (row.w or 1) * cell - 2, (row.h or 1) * cell - 2
    local color = RARITY_COLORS[tostring(row.rarity or "normal")] or RARITY_COLORS.normal
    local over, clicked = p:hit(x, y, w, h)
    local on = chosen ~= nil and row.item_id == chosen.item_id
    p:rect(x, y, w, h, {
        color = faded(color, (on or over) and 60 or 28), rounding = 4,
        border = on and theme.accent or faded(color, over and 230 or 110), border_width = on and 2 or 1,
    })
    local art = Items.icon(row)
    if art then p:image(x + 3, y + 3, art, { width = w - 6, height = h - 6 }) end
    if (row.stack or 1) > 1 then p:text(x + 4, y + 2, tostring(row.stack), { size = 12, font = "semibold", color = theme.text, shadow = true }) end
    if Lock.is_locked(row) then
        p:rect(x, y, w, h, { color = faded(theme.ink, 120), rounding = 4, border = theme.warning, border_width = 1 })
        p:icon(x + w / 2 - 9, y + h / 2 - 9, "lock", { size = 18, color = theme.warning })
    end
    if not clicked then return end
    if locking then Lock.toggle(row) else inv.sel = row.item_id end
end

local function inventory_grid(theme, rows, chosen, locking)
    local cell = math.max(24, math.min(52, math.floor((kit.width() or 480) / COLS)))
    kit.canvas(cell * COLS, cell * ROWS, function(p)
        for y = 0, ROWS - 1 do
            for x = 0, COLS - 1 do
                p:rect(x * cell + 1, y * cell + 1, cell - 2, cell - 2, { color = faded(theme.raised, 110), rounding = 4, border = faded(theme.muted, 45), border_width = 1 })
            end
        end
        local taken = {}
        for _, row in ipairs(rows) do
            if row.x and row.y then
                draw_item(p, theme, row, cell, chosen, locking)
                for cx = row.x, row.x + (row.w or 1) - 1 do
                    for cy = row.y, row.y + (row.h or 1) - 1 do taken[cy * COLS + cx] = true end
                end
            end
        end
        for cy = 0, ROWS - 1 do
            for cx = 0, COLS - 1 do
                if not taken[cy * COLS + cx] then
                    local x, y = cx * cell + 1, cy * cell + 1
                    if Lock.cell_locked(cx, cy) then p:icon(x + cell / 2 - 9, y + cell / 2 - 9, "lock", { size = 16, color = faded(theme.warning, 190) }) end
                    if locking then
                        local over, clicked = p:hit(x, y, cell - 2, cell - 2)
                        if over then p:rect(x, y, cell - 2, cell - 2, { rounding = 4, border = theme.warning, border_width = 1 }) end
                        if clicked then Lock.toggle({ x = cx, y = cy }) end
                    end
                end
            end
        end
    end)
end

local STASH_RULES = { tabs = true }

local function add_item_rule(list, rule)
    rule.key = "stash_rules_item_" .. (#list + 1) .. "_" .. math.floor(core.get_update_time())
    table.insert(list, 1, rule)
    Store.touch()
    Editor.edit(list, rule, STASH_RULES)
end

local function item_details(row, list)
    local item = Items.normalize(row, false)
    kit.text(tostring(item.name or item.base or "?"), { color = RARITY_COLORS[tostring(row.rarity or "normal")] })
    local rule = Rules.first(list, item)
    local stays = require("bot.modules.stash").stays(Store.module("stash"), row)
    local tab = rule and rule.tabs and rule.tabs ~= "" and rule.tabs or row.class == "StackableCurrency" and "Currency" or "Everything else"
    kit.kv("Goes to", stays and "Stays in your bag" or tab)
    kit.kv("Because", stays or rule and "Your rule for " .. Editor.title(rule) or "It has no tab of its own")
    local ex = Items.value_ex(row)
    kit.kv("Worth", ex and short_number(ex) .. " ex" or "No price")
    if row.class and kit.button("Choose a tab for this kind", { kind = "secondary", icon = "plus" }) then
        add_item_rule(list, Rules.rule({ row.class }, {}, {}, { tabs = "" }))
    end
    if not item.base then return end
    if row.class then kit.same_line() end
    if kit.button("Only for this item", { kind = "secondary", icon = "plus" }) then
        add_item_rule(list, Rules.rule({}, { item.base }, {}, { tabs = "" }))
    end
    local kept = Lock.keeps(item.base, row.name)
    if kit.button(kept and "Put it into the stash again" or "Always keep it in my bag", { kind = "ghost", icon = "package" }) then
        Lock.set_kept(item.base, not kept)
        if kept and row.name then Lock.set_kept(tostring(row.name), false) end
    end
    Parts.more("item", "All details", function()
        kit.kv("Kind", row.class and Editor.class_name(row.class) or "?")
        kit.kv("Base", tostring(item.base))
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

local function locking(theme, rows)
    kit.text("Click an item or an empty slot. What lies in a locked slot is never stashed, sold or reforged.", { muted = true })
    inventory_grid(theme, rows or {}, nil, true)
    local n = Lock.count()
    kit.kv("Locked slots", n == 0 and "None" or n .. " of " .. COLS * ROWS)
    if n > 0 and kit.button("Unlock all", { kind = "ghost", icon = "x" }) then Lock.clear() end
    Parts.link("Lock with a key", "Set the key for locking inside the game", "controls")
end

local function inventory_card(theme, list)
    kit.card("Your bag", function()
        core.imgui.push_id("inventory_view")
        local rows = inventory_rows()
        local ch, view = kit.segmented("bag_view", { "Where does it go?", "Lock slots" }, inv.view)
        if ch then inv.view = view end
        if inv.view == 2 then
            locking(theme, rows)
        elseif not rows then
            kit.empty("package", "Not in the game yet", "Your bag shows up here once you play.")
        elseif #rows == 0 then
            kit.empty("package", "Your bag is empty", "Items you carry show up here.")
        else
            local chosen = rows[1]
            for _, row in ipairs(rows) do
                if row.item_id == inv.sel then chosen = row end
            end
            kit.text("Click an item to see which tab it goes to.", { muted = true })
            inventory_grid(theme, rows, chosen, false)
            item_details(chosen, list)
        end
        core.imgui.pop_id()
    end)
end

function P.draw(theme)
    local sm = Store.module("stash")
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            tabs_card(theme, sm)
            kit.card("Items with a tab of their own", function()
                kit.text("The first rule that fits an item decides where it goes.", { muted = true })
                Editor.list("stash_rules", sm.rules, nil, STASH_RULES)
            end)
            return
        end
        kit.card("After every map", function()
            W.toggle(sm, "enabled", "Empty my bag into the stash")
            W.toggle(sm, "identify", "Identify items first", "With Scrolls of Wisdom")
            W.toggle(sm, "any_tab", "Use another tab when one is full")
        end)
        kit.card("What stays in your bag", function()
            W.number(sm, "keep_waystones", "Waystones", { min = 0, max = 60 })
            W.number(sm, "keep_tablets", "Tablets", { min = 0, max = 60 })
            W.text(sm, "keep_text", "Also these items", "Names with commas between them")
        end)
        inventory_card(theme, sm.rules)
    end)
end

return P
