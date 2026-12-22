local Bot = require("bot.init")
local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local Rules = require("bot.rules")
local Items = require("bot.items")
local W = require("bot.widgets")
local Atlas = require("bot.atlas")
local Progression = require("bot.progression")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local UI = {}

local kit = core.ui.kit
local tab = 1
local TABS = { "Home", "Modules", "Loot", "Stash & Vendor", "Atlas", "Combat", "Priorities", "Breaks & Stats", "Debug" }
local profile_name = ""
local editors = {}
local key_capture = { active = false, armed = false }

local VK_NAMES = {
    [0x01] = "Left mouse", [0x02] = "Right mouse", [0x04] = "Middle mouse", [0x05] = "Mouse 4", [0x06] = "Mouse 5",
    [0x08] = "Backspace", [0x09] = "Tab", [0x0D] = "Enter", [0x10] = "Shift", [0x11] = "Ctrl", [0x12] = "Alt",
    [0x13] = "Pause", [0x14] = "Caps Lock", [0x20] = "Space", [0x21] = "Page Up", [0x22] = "Page Down", [0x23] = "End",
    [0x24] = "Home", [0x2D] = "Insert", [0x2E] = "Delete", [0xC0] = "`",
}

local function key_name(vk)
    if not vk or vk == 0 then return "None" end
    if VK_NAMES[vk] then return VK_NAMES[vk] end
    if vk >= 0x70 and vk <= 0x87 then return "F" .. (vk - 0x6F) end
    if (vk >= 0x30 and vk <= 0x39) or (vk >= 0x41 and vk <= 0x5A) then return string.char(vk) end
    if vk >= 0x60 and vk <= 0x69 then return "Num " .. (vk - 0x60) end
    return string.format("0x%02X", vk)
end

local key_target = nil

local function key_button(t, field, label, detail)
    kit.field(label, function()
        if key_target == field then
            if not key_capture.armed then
                if not core.input.is_key_down(0x01) then key_capture.armed = true end
            elseif core.input.is_key_down(0x1B) then
                key_target = nil
            else
                for vk = 2, 254 do
                    if vk ~= 0x1B and core.input.is_key_down(vk) then
                        t[field] = vk
                        Store.touch()
                        key_target = nil
                        break
                    end
                end
            end
        end
        if kit.button(key_target == field and "Press a key (Esc cancels)" or key_name(t[field]), { kind = "secondary" }) then
            key_target, key_capture.armed = field, false
        end
    end, { detail = detail })
end


local function header(theme)
    local c = Store.cfg()
    kit.grid(5, function(i)
        if i == 1 then
            kit.stat("Bot", Bot.running and "RUNNING" or "STOPPED", { unit = Bot.phase })
        elseif i == 2 then
            kit.stat("Clearing", tostring(c.strategy or "-"))
        elseif i == 3 then
            kit.stat("Atlas", tostring(Store.module("device").strategy or "Default"))
        elseif i == 4 then
            local m = Bot.map
            kit.stat("Map", m and tostring(m.name) or "-", { unit = m and W.fmt_time((core.get_update_time() - m.started) / 1000) or nil })
        else
            local maps, value = Bot.stats.per_hour()
            kit.stat("Per hour", string.format("%.1f maps", maps), { unit = string.format("%.2f div", value) })
        end
    end, { min = 180 })
    kit.space(4)
    if kit.button(Bot.running and "Stop" or "Start", { kind = Bot.running and "danger" or "primary", icon = W.icon(Bot.running and "square" or "play") }) then
        Bot.toggle()
    end
    kit.same_line()
    if kit.button(Bot.stop_after_map and "Stop scheduled" or "Stop after this map", { kind = "secondary", icon = W.icon("clock") }) then
        Bot.stop_after_map = not Bot.stop_after_map
    end
    kit.same_line()
    if key_capture.active then
        if not key_capture.armed then
            if not core.input.is_key_down(0x01) then key_capture.armed = true end
        elseif core.input.is_key_down(0x1B) then
            key_capture.active = false
        else
            for vk = 2, 254 do
                if vk ~= 0x1B and core.input.is_key_down(vk) then
                    c.hotkey = vk
                    Store.touch()
                    key_capture.active = false
                    break
                end
            end
        end
    end
    if kit.button(key_capture.active and "Press a key (Esc cancels)" or ("Start/Stop key: " .. key_name(c.hotkey)), { kind = "ghost", icon = W.icon("keyboard") }) then
        key_capture.active, key_capture.armed = true, false
    end
    kit.text(Bot.status, { muted = true })
    if #Bot.errors > 0 then kit.callout("error", table.concat(Bot.errors, "\n"), { title = "Modules that failed to load" }) end
end

local function profile_row()
    local names = Store.profile_names()
    local index = 1
    for i, n in ipairs(names) do
        if n == Store.profile_name() then index = i end
    end
    kit.field("Settings profile", function()
        local ch, i = kit.dropdown("bot_profile", names, index)
        if ch then Store.select(names[i]) end
    end)
    kit.field("New profile", function()
        local _, v = kit.input("bot_profile_name", profile_name, { hint = "Name", reserve = 190 })
        profile_name = v
        kit.same_line()
        if kit.button("New", { kind = "secondary" }) and Store.create(profile_name, false) then profile_name = "" end
        kit.same_line()
        if kit.button("Copy", { kind = "secondary" }) and Store.create(profile_name, true) then profile_name = "" end
        kit.same_line()
        if kit.button("Delete", { kind = "danger" }) then Store.delete(Store.profile_name()) end
    end, { detail = "New starts from the defaults, Copy from this profile", wide = true })
end

local function strategy_row()
    local c = Store.cfg()
    local names, index = {}, 1
    for i, st in ipairs(Bot.STRATEGIES) do
        names[i] = st.name
        if st.name == c.strategy then index = i end
    end
    kit.field("Clearing strategy", function()
        local ch, i = kit.dropdown("bot_strategy", names, index)
        if ch then Bot.apply_strategy(names[i]) end
    end, { detail = Bot.STRATEGIES[index] and Bot.STRATEGIES[index].text or nil })
end

local function draw_home(theme)
    local c = Store.cfg()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Profile and clearing strategy", function()
                profile_row()
                strategy_row()
            end)
            kit.card("Leave the map when", function()
                local cl = c.clearing
                W.number(cl, "time_limit", "Time limit", { min = 0, max = 60, unit = "min", detail = "0 = no limit" })
                W.toggle(cl, "require_completed", "Map completed", "All required map objectives are done")
                W.number(cl, "explore_pct", "Explored at least", { min = 0, max = 100, unit = "%" })
                W.toggle(cl, "kill_bosses", "Kill the map boss")
                W.toggle(cl, "kill_rares", "Kill all rares seen")
                W.toggle(cl, "kill_nearby", "Kill monsters nearby")
                W.number(cl, "nearby_distance", "Nearby means within", { min = 5, max = 150, unit = "cells" })
                W.number(cl, "mob_limit", "Limit number of mobs", { min = 0, max = 500, detail = "How many nearby monsters are targeted at once; 0 = no limit" })
                W.number(cl, "fight_distance", "Fight distance", { min = 0, max = 80, unit = "cells", detail = "How close to walk to a target before fighting; 0 = the range of your skills" })
                W.number(cl, "wake_radius", "Circle around a sleeping boss", { min = 8, max = 80, unit = "cells", detail = "Radius to walk around a boss that has not woken up yet" })
                W.number(cl, "max_deaths", "Leave after deaths", { min = 1, max = 10 })
                W.toggle(cl, "leave_when_full", "Leave when the inventory is full")
                W.toggle(cl, "town_when_full", "Come back after stashing (town run)")
            end)
        else
            kit.card("Current map", function()
                local m = Bot.map
                if not m then
                    kit.empty(W.icon("map") or "map", "Not in a map", "Start the bot in your hideout or in a map.")
                    return
                end
                kit.kv("Map", tostring(m.name))
                kit.kv("Time", W.fmt_time((core.get_update_time() - m.started) / 1000))
                kit.kv("Kills", m.kills .. " (" .. m.rare_kills .. " rare)")
                kit.kv("Loot picked", m.loot)
                local clear = Bot.by_id.clear
                if clear then
                    kit.kv("Explored", string.format("%d%%", math.floor(clear.explored() * 100)))
                    kit.kv("Boss", clear.boss_state())
                    local floor, open = clear.floor()
                    kit.kv("Floor (walk region)", tostring(floor or "?") .. (open and "  - unexplored parts left" or "  - fully explored"))
                end
                local cur = Tasks.current
                kit.kv("Task", cur and cur.label or "-")
                kit.kv("Movement", Move.status)
            end)
            kit.card("Recent events", function()
                if #Bot.events == 0 then kit.text("Nothing yet.", { muted = true }) end
                for i = 1, math.min(10, #Bot.events) do
                    local e = Bot.events[i]
                    kit.text(os.date("%H:%M:%S", e.at) .. "  " .. e.text, { muted = i > 1 })
                end
            end)
        end
    end)
end

local function module_card(m)
    local mc = Store.module(m.id)
    core.imgui.push_id("mod_" .. m.id)
    kit.card(m.name, function()
        local on = Bot.enabled(m)
        kit.field("Enabled", function()
            local ch, v = kit.switch("mod_" .. m.id, on)
            if ch then
                mc.enabled = v
                Store.touch()
            end
        end, { detail = m.text })
        if on and m.settings then
            local ok, err = pcall(m.settings, mc, W)
            if not ok then kit.text("settings error: " .. tostring(err), { muted = true }) end
        end
    end)
    core.imgui.pop_id()
end

local selected_module = nil

local ELSEWHERE = { loot = true, clear = true, device = true, stash = true, vendor = true, exchange = true, merchant = true, guildrestock = true, reforge = true }

local MODULE_ICONS = {
    abyss = { "layers" },
    breach = { "radar" },
    breakables = { "sword" },
    checkpoints = { "map-pin" },
    chests = { "package" },
    delirium = { "brain" },
    doors = { "key" },
    essence = { "gem" },
    exiles = { "user" },
    expedition = { "rocket" },
    monoliths = { "library" },
    remnants = { "flask-conical" },
    revive = { "heart-pulse" },
    ritual = { "skull" },
    shrines = { "sparkles" },
    specials = { "puzzle" },
    strongbox = { "lock" },
    transitions = { "move" },
    vaal = { "blocks" },
    waypoints = { "compass" },
    wildwood = { "wand-sparkles" },
    well = { "flask-conical" },
    omens = { "sparkles" },
    questitems = { "scroll-text" },
    hideout = { "house" },
    vaaltemple = { "blocks" },
}

local function module_icon(m)
    for _, name in ipairs(MODULE_ICONS[m.id] or {}) do
        local v = W.icon(name)
        if v then return v end
    end
    return W.icon(m.icon) or W.icon("sparkles")
end

local function draw_modules(theme)
    local list = {}
    for _, m in ipairs(Bot.modules) do
        if not ELSEWHERE[m.id] then list[#list + 1] = m end
    end
    if #list == 0 then return end
    table.sort(list, function(a, b) return tostring(a.name) < tostring(b.name) end)
    local current = list[1]
    for _, m in ipairs(list) do
        if m.id == selected_module then current = m end
    end
    selected_module = current.id
    kit.columns({ 1, 2 }, function(col)
        if col == 1 then
            kit.card("Modules", function()
                for _, m in ipairs(list) do
                    local on = Bot.enabled(m)
                    if kit.item("modtab_" .. m.id, m.name, {
                        icon = module_icon(m), selected = m.id == current.id,
                        dot = on and theme.success or theme.muted, detail = on and "on" or "off",
                    }) then
                        selected_module = m.id
                    end
                end
            end)
        else
            module_card(current)
        end
    end)
end

local function editor(id)
    editors[id] = editors[id] or { open = nil, query = "", found = {} }
    return editors[id]
end

local function pretty_class(id)
    local known = Items.class_labels()[id]
    if known then return known end
    local s = tostring(id):gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2")
    return s
end

local OP_WORDS = { [">="] = "is at least", ["<="] = "is at most", ["=="] = "is", ["!="] = "is not" }
local OP_TEXT = { ["=="] = "contains", ["!="] = "does not contain" }

local function op_label(field, op)
    if field and field.kind == "text" then return OP_TEXT[op] or "contains" end
    return OP_WORDS[op] or op
end

local function ops_for(field)
    if field.kind == "bool" or field.kind == "text" then return { "==", "!=" } end
    return { ">=", "<=", "==", "!=" }
end

local function cond_text(c)
    local f = Rules.field(c.field)
    if not f then return "" end
    local v = c.value
    if f.kind == "bool" then
        return f.label .. " " .. ((c.op == "!=") == (v == true) and "no" or "yes")
    end
    if f.kind == "rarity" then v = tostring(v):gsub("^%l", string.upper) end
    if f.kind == "text" then v = '"' .. tostring(v) .. '"' end
    return f.label .. " " .. op_label(f, c.op) .. " " .. tostring(v)
end

local function sorted_keys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out)
    return out
end

local function rule_title(rule)
    if rule.all then return "All items" end
    local parts = {}
    for _, c in ipairs(sorted_keys(rule.classes)) do parts[#parts + 1] = pretty_class(c) end
    for _, b in ipairs(sorted_keys(rule.bases)) do parts[#parts + 1] = b end
    if #parts == 0 then return "All items" end
    if #parts > 3 then return table.concat(parts, ", ", 1, 3) .. " +" .. (#parts - 3) end
    return table.concat(parts, ", ")
end

local function rule_detail(rule, opts)
    local parts = {}
    for _, c in ipairs(rule.conds or {}) do parts[#parts + 1] = cond_text(c) end
    local text = table.concat(parts, ", ")
    if opts and opts.tabs then text = (text ~= "" and (text .. "  ") or "") .. "-> " .. ((rule.tabs and rule.tabs ~= "") and rule.tabs or "dump tabs") end
    return text
end

local function cond_rows(id, rule)
    local fields, labels = Rules.FIELDS, {}
    for i, f in ipairs(fields) do labels[i] = f.label end
    local remove = nil
    for ci, cnd in ipairs(rule.conds) do
        core.imgui.push_id("cond" .. ci)
        local f = Rules.field(cnd.field) or fields[1]
        local fi = 1
        for i, x in ipairs(fields) do
            if x.id == f.id then fi = i end
        end
        local ch, i = kit.dropdown("field", labels, fi, { width = 170 })
        if ch then
            f = fields[i]
            cnd.field = f.id
            cnd.op = ops_for(f)[1]
            cnd.value = f.kind == "rarity" and "rare" or (f.kind == "bool" and true or (f.kind == "text" and "" or 0))
            Store.touch()
        end
        kit.same_line()
        local ops = ops_for(f)
        local words, oi = {}, 1
        for k, o in ipairs(ops) do
            words[k] = op_label(f, o)
            if o == cnd.op then oi = k end
        end
        local och, o = kit.dropdown("op", words, oi, { width = 140 })
        if och then
            cnd.op = ops[o]
            Store.touch()
        end
        kit.same_line()
        if f.kind == "rarity" then
            local names = { "Normal", "Magic", "Rare", "Unique" }
            local ri = 1
            for k, r in ipairs(Rules.RARITY_NAMES) do
                if r == tostring(cnd.value):lower() then ri = k end
            end
            local rch, r = kit.dropdown("value", names, ri, { width = 110 })
            if rch then cnd.value = Rules.RARITY_NAMES[r]; Store.touch() end
        elseif f.kind == "bool" then
            local bch, b = kit.switch("value", cnd.value == true)
            if bch then cnd.value = b; Store.touch() end
        elseif f.kind == "text" then
            local tch, t = kit.input("value", tostring(cnd.value or ""), { width = 160 })
            if tch then cnd.value = t; Store.touch() end
        else
            local nch, n = kit.number("value", tonumber(cnd.value) or 0, { decimals = 2, step = 1, width = 130, max = 1e9 })
            if nch then cnd.value = n; Store.touch() end
        end
        kit.same_line()
        local xi = W.icon("x")
        if kit.button(xi and "" or "Remove", { kind = "ghost", icon = xi }) then remove = ci end
        core.imgui.pop_id()
    end
    if remove then
        table.remove(rule.conds, remove)
        Store.touch()
    end
    if kit.button("Add condition", { kind = "ghost", icon = W.icon("plus") }) then
        rule.conds[#rule.conds + 1] = { field = "rarity", op = ">=", value = "rare" }
        Store.touch()
    end
end

local function rule_body(id, rule, opts)
    local ed = editor(id)
    core.imgui.push_id("body")
    kit.space(4)
    kit.text("WHICH ITEMS", { muted = true })
    local ach, all = kit.toggle("Every item (only the conditions count)", rule.all == true)
    if ach then rule.all = all; Store.touch() end
    if not rule.all then
        local classes = Items.pick_classes()
        local labels = { "Add an item class..." }
        for _, c in ipairs(classes) do labels[#labels + 1] = pretty_class(c) end
        local cch, ci = kit.dropdown("add_class", labels, 1, { width = 260, search = true })
        if cch and ci > 1 then
            rule.classes[classes[ci - 1]] = true
            Store.touch()
        end
        kit.same_line()
        local bch, q = kit.input("base_query", ed.query, { hint = "Add a base: type a name, e.g. Divine Orb" })
        if bch then
            ed.query = q
            ed.found = Items.find_bases(q, 8)
        end
        for _, b in ipairs(ed.found) do
            if not rule.bases[b] then
                kit.same_line()
                if kit.button("+ " .. b, { kind = "ghost" }) then
                    rule.bases[b] = true
                    Store.touch()
                end
            end
        end
        local chosen, keys = {}, {}
        for _, c in ipairs(sorted_keys(rule.classes)) do
            chosen[#chosen + 1] = pretty_class(c)
            keys[#keys + 1] = { "class", c }
        end
        for _, b in ipairs(sorted_keys(rule.bases)) do
            chosen[#chosen + 1] = b
            keys[#keys + 1] = { "base", b }
        end
        if #chosen == 0 then
            kit.text("No class or base yet: the rule matches every item.", { muted = true })
        else
            local rm = kit.chips("chosen", chosen)
            if rm then
                local k = keys[rm]
                if k[1] == "class" then rule.classes[k[2]] = nil else rule.bases[k[2]] = nil end
                Store.touch()
            end
        end
    end
    kit.space(6)
    kit.text("ONLY WHEN", { muted = true })
    cond_rows(id, rule)
    if opts and opts.tabs then
        kit.space(6)
        kit.text("PUT INTO", { muted = true })
        local tch, t = W.tab_picker("tabs", rule.tabs or "", "Dump tabs")
        if tch then rule.tabs = t; Store.touch() end
    end
    if opts and opts.extra then
        kit.space(6)
        opts.extra(rule)
    end
    kit.space(6)
    core.imgui.pop_id()
end

local function rules_list(id, list, title, opts)
    core.imgui.push_id(id)
    local ed = editor(id)
    kit.section(title)
    local rows = {}
    for i, rule in ipairs(list) do
        rule.key = rule.key or (id .. "_" .. tostring(i) .. "_" .. tostring(os.time()))
        rows[i] = {
            key = rule.key, title = rule_title(rule), detail = rule_detail(rule, opts),
            enabled = rule.enabled ~= false, icon = W.icon(rule.all and "layers" or "filter"),
        }
    end
    if #rows == 0 then
        kit.text("No rules yet.", { muted = true })
    else
        local ev = kit.sortable("list", rows, {
            open = ed.open, toggle = true, removable = true, drag = true,
            body = function(i) rule_body(id .. "_" .. i, list[i], opts) end,
        })
        if ev then
            if ev.kind == "move" then
                local r = table.remove(list, ev.from)
                table.insert(list, ev.to, r)
            elseif ev.kind == "toggle" then
                list[ev.index].enabled = ev.value
            elseif ev.kind == "open" then
                ed.open = ed.open ~= ev.key and ev.key or nil
            elseif ev.kind == "remove" then
                table.remove(list, ev.index)
            end
            Store.touch()
        end
    end
    if kit.button("Add rule", { kind = "secondary", icon = W.icon("plus") }) then
        local r = Rules.rule({}, {}, {}, opts and opts.tabs and { tabs = "" } or nil)
        r.key = id .. "_new_" .. tostring(#list + 1) .. "_" .. tostring(os.time())
        list[#list + 1] = r
        ed.open = r.key
        Store.touch()
    end
    core.imgui.pop_id()
end
UI.rules_list = rules_list

local view = { loot = 1, stash = 1, vendor = 1 }

local function draw_loot()
    local mc = Store.module("loot")
    kit.card("Loot", function()
        kit.grid(2, function(i)
            if i == 1 then
                W.toggle(mc, "enabled", "Pick up loot")
                W.toggle(mc, "apply_filter", "Take what the loot filter shows", "Only items your in-game filter shows AND the rules accept")
                W.toggle(mc, "overlay", "Mark wanted items on the ground")
            else
                W.toggle(mc, "gold_pickup", "Pick up gold")
                W.toggle(mc, "uniques_all", "Pick up all uniques")
                W.number(mc, "gold", "Gold piles from", { min = 0, max = 100000, step = 50 })
                W.number(mc, "min_value", "Anything worth at least", { min = 0, max = 1000, decimals = 2, step = 0.05, unit = "div", detail = "Market price; 0 = off" })
                W.number(mc, "radius", "Search radius", { min = 0, max = 500, unit = "cells", detail = "0 = every item the game has loaded" })
            end
        end, { min = 360 })
    end)
    kit.card("Loot rules", function()
        local ch, i = kit.segmented("loot_view", { "Pick up (" .. #mc.rules .. ")", "Never pick up (" .. #mc.ignore .. ")" }, view.loot)
        if ch then view.loot = i end
        kit.text(view.loot == 1 and "An item is picked up when any rule matches. Click a rule to edit it, drag to reorder."
            or "These rules win over everything else: a matching item is never picked up.", { muted = true })
        if view.loot == 1 then
            rules_list("loot_rules", mc.rules, "Pick up when")
        else
            rules_list("loot_ignore", mc.ignore, "Never pick up when")
        end
    end)
end

local INV_COLS, INV_ROWS = 12, 5
local INV_REFRESH_MS = 500
local RARITY_COLORS = {
    normal = { 200, 200, 200, 255 }, magic = { 136, 136, 255, 255 }, rare = { 255, 255, 119, 255 }, unique = { 200, 110, 50, 255 },
}
local inv = { at = -math.huge, rows = nil, sel = nil }

local function faded(color, alpha)
    return { color[1], color[2], color[3], alpha }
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
    if v >= 100 then return string.format("%.0f", v) end
    return string.format("%.1f", v)
end

local function inventory_grid(rows, selected)
    local th = core.ui.theme()
    local cell = math.max(24, math.min(52, math.floor((kit.width() or 480) / INV_COLS)))
    kit.canvas(cell * INV_COLS, cell * INV_ROWS, function(p)
        for y = 0, INV_ROWS - 1 do
            for x = 0, INV_COLS - 1 do
                p:rect(x * cell + 1, y * cell + 1, cell - 2, cell - 2, { color = faded(th.raised, 110), rounding = 4, border = faded(th.muted, 45), border_width = 1 })
            end
        end
        for _, row in ipairs(rows) do
            if row.x and row.y then
                local x, y = row.x * cell + 1, row.y * cell + 1
                local w, h = (row.w or 1) * cell - 2, (row.h or 1) * cell - 2
                local color = RARITY_COLORS[tostring(row.rarity or "normal")] or RARITY_COLORS.normal
                local over, clicked = p:hit(x, y, w, h)
                local on = selected ~= nil and row.item_id == selected.item_id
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
                if clicked then inv.sel = row.item_id end
            end
        end
    end)
end

local function yes_no(v)
    return v and "Yes" or "No"
end

local function add_item_rule(list, rule)
    rule.key = "stash_rules_item_" .. tostring(#list + 1) .. "_" .. tostring(math.floor(core.get_update_time()))
    table.insert(list, 1, rule)
    editor("stash_rules").open = rule.key
    Store.touch()
end

local function inventory_details(row, list)
    local item = Items.normalize(row, false)
    local rarity = tostring(row.rarity or "normal")
    kit.text(tostring(item.name or item.base or "?"), { color = RARITY_COLORS[rarity] })
    kit.kv("Item class", row.class and pretty_class(row.class) or "?")
    kit.kv("Base", tostring(item.base or "?"))
    kit.kv("Rarity", (rarity:gsub("^%l", string.upper)))
    if row.ilvl then kit.kv("Item level", row.ilvl) end
    if item.tier or row.tier then kit.kv("Waystone tier", item.tier or row.tier) end
    if (row.max_stack or 1) > 1 or item.stack > 1 then kit.kv("Stack size", item.stack) end
    kit.kv("Size (width x height)", item.width .. " x " .. item.height)
    kit.kv("Identified", yes_no(item.identified))
    kit.kv("Corrupted", yes_no(item.corrupted))
    local ex = Items.value_ex(row)
    kit.kv("Market value", ex and (short_number(ex) .. " ex") or "no price")
    local any = false
    for _, m in ipairs(row.mods or {}) do
        for _, line in ipairs(Items.mod_lines(m)) do
            if not any then
                any = true
                kit.space(4)
                kit.text("MODS", { muted = true })
            end
            kit.text(tostring(line) .. (m.implicit and "  (implicit)" or m.name and ("  (" .. m.name .. ")") or ""))
        end
    end
    kit.space(4)
    local rule = Rules.first(list, item)
    if rule then
        kit.kv("Stash rule", rule_title(rule))
        kit.kv("Goes to", rule.tabs and rule.tabs ~= "" and rule.tabs or "dump tabs")
    else
        kit.kv("Stash rule", "none, goes to the dump tabs")
    end
    kit.space(4)
    if row.class and kit.button("Rule for this class", { kind = "primary", icon = W.icon("plus") }) then
        add_item_rule(list, Rules.rule({ row.class }, {}, {}, { tabs = "" }))
    end
    if item.base then
        if row.class then kit.same_line() end
        if kit.button("Rule for this base", { kind = "secondary", icon = W.icon("plus") }) then
            add_item_rule(list, Rules.rule({}, { item.base }, {}, { tabs = "" }))
        end
    end
end

local function draw_inventory(list)
    core.imgui.push_id("inventory_view")
    local rows = inventory_rows()
    if not rows then
        kit.text("Your inventory shows up here once you are in game.", { muted = true })
    elseif #rows == 0 then
        kit.text("Your inventory is empty.", { muted = true })
    else
        local selected = nil
        for _, row in ipairs(rows) do
            if row.item_id == inv.sel then selected = row end
        end
        selected = selected or rows[1]
        kit.columns({ 3, 2 }, function(i)
            if i == 1 then
                kit.text("Click an item to see everything a rule can check.", { muted = true })
                inventory_grid(rows, selected)
            else
                inventory_details(selected, list)
            end
        end)
    end
    core.imgui.pop_id()
end

local function draw_stash()
    local sm = Store.module("stash")
    local vm = Store.module("vendor")
    local ch, i = kit.segmented("stash_view", { "Stashing", "Vendoring", "Merchant", "Exchange", "Guild", "Reforge" }, view.stash)
    if ch then view.stash = i end
    kit.space(4)
    if view.stash == 1 then
        kit.card("Your inventory", function() draw_inventory(sm.rules) end)
        kit.card("Stashing", function()
            kit.grid(2, function(k)
                if k == 1 then
                    W.toggle(sm, "enabled", "Stash after every map")
                    W.toggle(sm, "identify", "Identify items first", "Uses Scrolls of Wisdom")
                    W.toggle(sm, "any_tab", "Use any tab when the named ones are full")
                    W.text(sm, "keep_text", "Always keep", "Base names, comma separated")
                else
                    W.tabs(sm, "dump_tabs", "Dump tabs", "Everything without a rule goes here")
                    W.tabs(sm, "currency_tabs", "Currency tabs", "None picked = dump tabs", "Dump tabs")
                    W.number(sm, "keep_waystones", "Keep waystones", { min = 0, max = 60 })
                    W.number(sm, "keep_tablets", "Keep tablets", { min = 0, max = 60 })
                end
            end, { min = 360 })
            if #W.stash_tabs() == 0 then kit.text("Open your stash once in game, then your tabs show up here to pick from.", { muted = true }) end
        end)
        kit.card("Stash rules", function()
            kit.text("The first matching rule decides the tab. Items without a rule go to the dump tabs.", { muted = true })
            rules_list("stash_rules", sm.rules, "Send to a tab when", { tabs = true })
        end)
    elseif view.stash == 3 then
        local mm = Store.module("merchant")
        if Bot.by_id.merchant then module_card(Bot.by_id.merchant) end
        kit.card("Merchant rules", function()
            kit.text("Items matching a rule are taken from the stash and listed in your Merchant's Tab. Only in your own hideout.", { muted = true })
            local mch, v = kit.segmented("merchant_view", { "List (" .. #mm.rules .. ")", "Never list (" .. #mm.ignore .. ")" }, view.merchant or 1)
            if mch then view.merchant = v end
            if (view.merchant or 1) == 1 then
                rules_list("merchant_rules", mm.rules, "List when", { extra = function(rule)
                    kit.text("PRICE", { muted = true })
                    W.number(rule, "price", "Price", { min = 0, max = 100000, decimals = 2, step = 1 })
                    W.segmented(rule, "currency", "Currency", { "divine", "exalted", "chaos", "annul" })
                    W.toggle(rule, "fixed", "Fixed price (never reprice)")
                    W.toggle(rule, "any_stash", "Take from any stash tab")
                    if not rule.any_stash then W.tabs(rule, "stash_tabs", "From stash tabs", nil, "None") end
                    W.toggle(rule, "any_merchant", "Any merchant tab")
                    if not rule.any_merchant then W.text(rule, "merchant_tabs", "Merchant tabs", "Comma separated tab names") end
                end })
            else
                rules_list("merchant_ignore", mm.ignore, "Never list when")
            end
        end)
    elseif view.stash == 4 then
        if Bot.by_id.exchange then module_card(Bot.by_id.exchange) end
    elseif view.stash == 5 then
        if Bot.by_id.guildrestock then module_card(Bot.by_id.guildrestock) end
    elseif view.stash == 6 then
        if Bot.by_id.reforge then module_card(Bot.by_id.reforge) end
    else
        kit.card("Vendoring", function()
            kit.callout("warning", "Every item that matches a sell rule is sold, also from your main inventory. Check your rules.")
            W.toggle(vm, "enabled", "Sell items after every map")
        end)
        kit.card("Vendor rules", function()
            local vch, v = kit.segmented("vendor_view", { "Sell (" .. #vm.rules .. ")", "Never sell (" .. #vm.ignore .. ")" }, view.vendor)
            if vch then view.vendor = v end
            if view.vendor == 1 then
                rules_list("vendor_rules", vm.rules, "Sell when")
            else
                rules_list("vendor_ignore", vm.ignore, "Never sell when")
            end
        end)
    end
end

local prog_view = { group = nil }

local function draw_progression(dm)
    local p = Progression.settings(dm)
    kit.card("Atlas Progression", function()
        local names, problems = {}, 0
        for _, g in ipairs(Progression.GROUPS) do
            for _, s in ipairs(g.states) do
                if Progression.enabled(p, g, s) and not s.disabled and not s.done() and Progression.errors(s) then problems += 1 end
            end
            names[#names + 1] = g.name
        end
        if problems > 0 then
            kit.callout("warning", "Some progression steps need other settings and will not finish until those are changed. Check the steps marked below.")
        end
        prog_view.group = prog_view.group or names[1]
        W.choice(prog_view, "group", "Group", names)
        for _, g in ipairs(Progression.GROUPS) do
            if g.name == prog_view.group then
                core.imgui.push_id("prog_" .. g.name)
                W.toggle(p.groups, g.name, "Run " .. g.name)
                local cur = Progression.current(g)
                for _, s in ipairs(g.states) do
                    local errs = Progression.errors(s)
                    if s.disabled then
                        kit.kv(s.name, s.done() and "done" or ("not supported" .. (s.reason and (": " .. s.reason) or "")))
                    else
                        local status = s.done() and "done" or (p.states[g.name][s.name] ~= true and "skipped" or (s == cur and "next" or "open"))
                        local detail = status
                        if errs and not s.done() then detail = status .. ", " .. table.concat(errs, "; ") end
                        W.toggle(p.states[g.name], s.name, s.name, detail)
                    end
                end
                core.imgui.pop_id()
            end
        end
    end)
end

local function draw_atlas()
    local dm = Store.module("device")
    local Device = Bot.by_id.device
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Map device", function()
                W.toggle(dm, "enabled", "Open the next map by itself")
                W.choice(dm, "strategy", "Atlas strategy", Atlas.STRATEGIES, Atlas.TEXT[dm.strategy or "Default"])
                if dm.strategy == "Biome Farmer" then
                    W.text(dm, "biomes", "Biomes", "Comma separated biome names, e.g. Forest, Desert, Swamp")
                end
                if dm.strategy == "Biome Farmer" or dm.strategy == "Cleansed Farmer" then
                    W.number(dm, "cost_limit", "Walk at most", { min = 1, max = 20, unit = "maps" })
                    W.toggle(dm, "skip_attempted", "Skip target maps already tried")
                end
                if dm.strategy == "Deliriousness Farmer" then
                    W.number(dm, "max_delirium", "Deliriousness up to", { min = 0, max = 500 })
                end
                if dm.strategy == "Jade Isles Rusher" then
                    W.toggle(dm, "jade_only_unlock", "Only unlock The Jade Isles", "Walks to The Jade Isles until they are open, but does not run them")
                end
                if dm.strategy == "Expedition Farmer" and EF then
                    W.choice(dm, "exp_mode", "Farming mode", EF.MODES, "Logbook Farming targets Expedition Logbook Atlas nodes. Expedition Boss Farming targets Expedition subarea boss nodes")
                    if dm.exp_mode ~= EF.MODES[2] then
                        W.choice(dm, "exp_subarea_policy", "Subarea policy", EF.POLICIES, "Actively Run: farm boss subareas as targets too. Run If Needed: only enter boss subareas when pathing toward a logbook. Blacklist: never run boss subareas, even if they block a path")
                    end
                    W.toggle(dm, "exp_auto_quest", "Progress the quest line", "Advances the Expedition quest line until the ocean is unlocked before farming logbooks. Off = farms logbooks right away")
                    W.toggle(dm, "exp_load_until_found", "Stop loading when a target is found", "Stops loading the Atlas once a runnable Expedition target is found")
                    W.toggle(dm, "exp_use_time_limit", "Time limit in Expedition areas", "Leaves logbooks, Expedition subareas and Kingsmarch after the time limit")
                    if dm.exp_use_time_limit then
                        W.number(dm, "exp_time_limit", "Expedition time limit", { min = 1, max = 60, unit = "min" })
                    end
                    W.toggle(dm, "exp_logbook_any", "Logbooks from any stash tab")
                    if not dm.exp_logbook_any then
                        W.tabs(dm, "exp_logbook_tabs", "Logbook stash tabs", "Tabs to withdraw Expedition Logbooks from when expanding the ocean")
                    end
                    W.text(dm, "exp_sagas", "Sagas to use", "Comma separated Saga names, withdrawn and activated before a logbook is used on the ocean")
                    if (dm.exp_sagas or "") ~= "" then
                        W.toggle(dm, "exp_saga_any", "Sagas from any stash tab")
                        if not dm.exp_saga_any then
                            W.tabs(dm, "exp_saga_tabs", "Saga stash tabs", "Tabs to withdraw Sagas from")
                        end
                        W.toggle(dm, "exp_sagas_optional", "Sagas are optional", "Off = stops the bot when a Saga is missing or cannot be activated")
                    end
                    W.toggle(dm, "exp_force_extend", "Extend the ocean next time", "Uses a logbook on the ocean at the next map choice, then turns itself off")
                    local okS, es = pcall(EF.status)
                    if okS and type(es) == "table" then
                        kit.kv("Expedition stage", tostring(es.stage or "-"))
                        kit.kv("Quest state", es.quest_order ~= nil and (tostring(es.quest_order) .. (es.quest_complete and " (complete)" or "") .. "  " .. tostring(es.quest_text or "")) or "not started")
                        if es.why then kit.kv("Last choice", tostring(es.why)) end
                        if es.kingsmarch then kit.kv("Kingsmarch", tostring(es.kingsmarch)) end
                    end
                end
                if dm.strategy == "Jade Isles Rusher" or dm.strategy == "Atlas Progression" or dm.strategy == "Expedition Farmer" then
                    W.number(dm, "attempted_cost", "Attempted map cost", { min = 1, max = 10, step = 0.1, decimals = 2, detail = "Path cost of maps already tried. A normal map costs 1.00" })
                end
                if dm.strategy == "Manual Map Clearer" then
                    kit.callout("info", "This mode only clears the map for you when inside. It never starts maps: you juice and open the map, the bot walks into your portal.")
                    W.toggle(dm, "manual_exit", "Exit the map when done", "Off = waits in the map until you leave it yourself")
                end
                W.toggle(dm, "prefer_unattempted", "Prefer maps not tried yet")
                W.toggle(dm, "avoid_corrupted", "Skip corrupted nodes")
                W.text(dm, "map_filter", "Map filter", "Map names never to run, comma separated (e.g. Ghetto, Sun Temple)")
                W.toggle(dm, "prefer_points", "Prefer passive point maps", "Favours nodes whose boss grants an Atlas passive point (any sub tree that is not full)")
                W.toggle(dm, "sacred_bloom", "Apply Sacred Bloom", "Uses a Sacred Bloom from the inventory on an Atlas node with wisps, once per node")
                W.number(dm, "atlas_load_limit_s", "Atlas load time limit", { min = 5, max = 120, unit = "s", detail = "How long to wait for more Atlas nodes to load" })
                W.number(dm, "atlas_node_limit", "Atlas node limit", { min = 100, max = 20000, detail = "At most this many nodes are loaded and considered, nearest first" })
                W.toggle(dm, "allow_unique", "Allow unique maps on the way")
                W.toggle(dm, "allow_citadels", "Allow Citadels on the way")
                W.text(dm, "prefer_content", "Prefer content", "Comma separated, e.g. Breach, Ritual, Boss")
                W.tabs(dm, "waystone_tabs", "Waystone stash tabs", "None picked = every map tab", "Every map tab")
                W.text(dm, "global_blacklist", "Never run maps with", "Comma separated mod words, checked on every waystone")
                W.toggle(dm, "stash_currency", "Take crafting currency from the stash")
                W.toggle(dm, "vendor_unmatched", "Vendor waystones no spec matches")
                W.toggle(dm, "vendor_blacklisted", "Vendor waystones with blacklisted mods")
                W.toggle(dm, "preroll_stash", "Pre-roll waystones in the stash")
                if dm.preroll_stash then
                    W.number(dm, "preroll_cap", "Pre-roll at most", { min = 1, max = 60, unit = "waystones" })
                end
                if Device then
                    local step, note, node = Device.status()
                    kit.kv("Step", tostring(step) .. (note and ("  (" .. note .. ")") or ""))
                    kit.kv("Next map", node and node.name or "-")
                end
            end)
            if dm.strategy == "Atlas Progression" then draw_progression(dm) end
            kit.card("Tablets", function()
                W.segmented(dm, "tablet_exalt", "Exalt tablets", { "off", "matching", "potential" }, "potential = also tablets that can still reach the wanted mods")
                for i, t in ipairs(dm.tablets) do
                    core.imgui.push_id("tablet" .. i)
                    kit.field("Slot " .. i, function()
                        local ch, v = kit.switch("tab_on_" .. i, t.enabled == true)
                        if ch then t.enabled = v; Store.touch() end
                        kit.same_line()
                        local tch, s = kit.input("tab_txt_" .. i, t.contains or "", { hint = "name or mod contains (empty = any)" })
                        if tch then t.contains = s; Store.touch() end
                    end)
                    if t.enabled then
                        W.text(t, "type", "Tablet type", "Any, or a word of the base name, e.g. Breach, Ritual, Delirium")
                        W.text(t, "blacklist", "Blacklisted mods", "Comma separated words")
                        W.toggle(t, "optional", "Optional (run the map without it)")
                        W.toggle(t, "roll", "Roll it with currency")
                        W.segmented(t, "regal", "Regal", { "off", "match", "complete" })
                    end
                    core.imgui.pop_id()
                end
            end)
        else
            kit.card("Waystone specs (tried from top to bottom)", function()
                local Ways = require("bot.waystones")
                W.segmented(dm, "spec_list", "Spec list", { "Normal", "Attempted" }, "Attempted is used for Atlas nodes already tried; when it has no enabled spec, Normal is used")
                local attempted = dm.spec_list == "Attempted"
                local list = attempted and Ways.attempted_list(dm) or dm.specs
                if attempted and #list == 0 then
                    kit.callout("info", "No attempted specs: attempted nodes use the Normal list.")
                end
                local remove = nil
                for i, sp in ipairs(list) do
                    core.imgui.push_id((attempted and "aspec" or "spec") .. i)
                    kit.section(i .. ". " .. tostring(sp.name))
                    W.text(sp, "name", "Name")
                    W.text(sp, "tiers", "Tiers", "e.g. 5-16 or 1,2,3")
                    W.segmented(sp, "rarity", "Target rarity", { "normal", "magic", "rare" })
                    W.toggle(sp, "preroll", "Pre-roll to the target rarity", "Transmutation / Alchemy / Regal")
                    W.toggle(sp, "keep", "Keep", "Waystones matching this spec are never vendored")
                    W.toggle(sp, "exalt", "Exalt rare ones")
                    if sp.exalt then
                        W.number(sp, "exalt_max", "Exalt up to", { min = 4, max = 6, unit = "mods" })
                    end
                    W.toggle(sp, "vaal", "Corrupt with a Vaal Orb")
                    W.toggle(sp, "omen_rolling", "Reroll bad mods with Chaos + omens")
                    if sp.omen_rolling then
                        W.text(sp, "omens", "Omens", "Comma separated omen names")
                    end
                    W.segmented(sp, "prefer", "Prefer", { "highest", "lowest" })
                    W.number(sp, "min_item_rarity", "Min item rarity", { min = 0, max = 300, unit = "%" })
                    W.number(sp, "min_monster_rarity", "Min monster rarity", { min = 0, max = 300, unit = "%" })
                    W.number(sp, "min_pack_size", "Min pack size", { min = 0, max = 300, unit = "%" })
                    W.number(sp, "min_monster_effectiveness", "Min monster effectiveness", { min = 0, max = 300, unit = "%" })
                    W.number(sp, "min_waystone_drop", "Min waystone drop chance", { min = 0, max = 1000, unit = "%" })
                    W.text(sp, "required", "Required mods", "Comma separated words the mods must contain")
                    W.text(sp, "blacklist", "Blacklisted mods", "Comma separated words the mods must not contain")
                    if kit.button("Remove spec " .. i, { kind = "ghost", icon = W.icon("trash-2") }) then remove = i end
                    core.imgui.pop_id()
                end
                if remove then
                    table.remove(list, remove)
                    Store.touch()
                end
                if kit.button("Add spec", { kind = "secondary", icon = W.icon("plus") }) then
                    list[#list + 1] = { name = "New spec", tiers = "1-16", rarity = "rare", required = "", blacklist = "", preroll = false, exalt = false, prefer = "highest", keep = false }
                    Store.touch()
                end
            end)
        end
    end)
end

local function draw_combat()
    local c = Store.cfg()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Evade", function()
                local e = c.evade
                local before = e.enabled
                W.toggle(e, "enabled", "Evade danger", "Steps out of ground effects, slams and projectiles")
                W.number(e, "distance", "Keep away from monsters", { min = 0, max = 80, unit = "cells" })
                W.toggle(e, "melee", "Evade melee attacks")
                for _, r in ipairs({ "white", "magic", "rare", "unique" }) do
                    W.toggle(e, r, "Evade " .. r .. " monsters")
                    if e[r] then
                        if e["distance_" .. r] == nil then e["distance_" .. r] = e.distance or 25 end
                        if e["melee_" .. r] == nil then e["melee_" .. r] = e.melee ~= false end
                        W.number(e, "distance_" .. r, "  Distance from " .. r, { min = 0, max = 80, unit = "cells" })
                        W.toggle(e, "melee_" .. r, "  Evade " .. r .. " melee attacks")
                    end
                end
                W.toggle(e, "stay_in_range", "Stay in skill range", "Only step to safe cells within reach of the target unless the danger is high")
                W.toggle(e, "on_death", "Evade on-death effects")
                W.toggle(e, "volatile", "Evade volatile monsters")
                W.toggle(e, "projectiles", "Evade projectiles")
                W.toggle(e, "skills", "Evade skills and boss patterns")
                W.toggle(e, "ground", "Evade ground effects")
                W.toggle(e, "beams", "Evade beams")
                W.toggle(e, "predict", "Predict monster movement")
                W.toggle(e, "boss_patterns", "Evade boss patterns", "Telegraphed boss attacks from the reference bot (" .. tostring(Bot.patterns and Bot.patterns.patterns or 0) .. " patterns)")
                W.toggle(e, "effect_patterns", "Evade exploding orbs and volatiles")
                W.toggle(e, "sanctum_patterns", "Evade Sanctum traps")
                W.toggle(e, "ultimatum_patterns", "Evade Ultimatum mechanics")
                W.toggle(e, "void_fog", "Evade Amanamu's void fog")
                W.number(e, "void_fog_radius", "Void fog distance", { min = 10, max = 100, unit = "cells" })
                W.toggle(e, "void_fog_high", "Void fog is high danger", "Lets the bot dodge roll out of the fog")
                W.toggle(e, "dodge", "Dodge roll")
                W.toggle(e, "dodge_high_only", "Dodge roll only in high danger")
                W.toggle(e, "dodge_boss_only", "Dodge roll only against bosses")
                W.toggle(e, "dodge_low_near_boss", "Dodge roll in low danger near bosses")
                W.toggle(e, "roll_travel", "Travel by dodge rolling", "Rolls along the path whenever the roll is ready and the way ahead is clear")
                W.toggle(e, "sprint_travel", "Sprint while no enemies are near", "Sprints along the path and stops the moment an enemy comes into range, then dodge rolling takes over again")
                W.number(e, "sprint_range", "Stop sprinting when an enemy is within", { min = 30, max = 200, unit = "cells" })
                W.toggle(e, "ignore_fog_targets", "Ignore targets in Amanamu's void fog")
                if kit.button("Apply evade settings", { kind = "secondary", icon = W.icon("check") }) or before ~= e.enabled then Bot.configure_evade() end
            end)
        else
            kit.card("Monster ignore system", function()
                local ig = c.ignore
                W.number(ig, "timer", "Ignore after", { min = 2, max = 60, unit = "s", detail = "A target that takes no damage for this long is ignored (immune, unreachable)" })
                W.number(ig, "threshold", "Counts as no damage below", { min = 0, max = 50, decimals = 1, step = 0.5, unit = "%" })
                W.toggle(ig, "white", "Handle white monsters")
                W.toggle(ig, "magic", "Handle magic monsters")
                W.toggle(ig, "rare", "Handle rare monsters")
                W.toggle(ig, "unique", "Handle unique monsters")
            end)
            kit.card("Movement", function()
                W.toggle(c.movement, "background", "Keep running in the background", "The bot keeps going while you are in another window (direct actions work without focus)")
                W.toggle(c.movement, "auto_login", "Log in again after a disconnect", "While the bot runs: presses Enter on the login screen (saved login details, up to 3 tries). The game window must be in front")
                key_button(c.movement, "portal_key", "Portal key", "Your in-game key for 'Use Portal' (only used when Unlisted cannot open the portal directly)")
                W.toggle(c.movement, "mouse_fallback", "Use the mouse when direct actions are refused",
                    "Off: walking, looting and clicking objects only run as direct game actions, the cursor is never moved")
                if Move.native_why then kit.callout("warning", "Direct movement is refused right now: " .. Move.native_why) end
            end)
            kit.card("Fighting", function()
                kit.text("The bot fights with your Co-Pilot rotation, combos and flasks. While the bot runs it turns combat and flasks on by itself and only attacks what the map clearing rules allow.", { muted = true })
            end)
        end
    end)
end

local function draw_priorities()
    local c = Store.cfg()
    kit.card("Priority multipliers", function()
        kit.text("Every task gets base points times this multiplier, less with distance. Higher = done earlier.", { muted = true })
        if kit.button("Reset all", { kind = "ghost", icon = W.icon("rotate-ccw") }) then
            for _, m in ipairs(Bot.modules) do
                for _, p in ipairs(m.priorities or {}) do c.priorities[p.key] = p.default end
            end
            Store.touch()
        end
        local rows = {}
        for _, m in ipairs(Bot.modules) do
            for _, p in ipairs(m.priorities or {}) do rows[#rows + 1] = p end
        end
        table.sort(rows, function(a, b) return a.label < b.label end)
        for _, p in ipairs(rows) do
            local ch, v = kit.slider(p.label, c.priorities[p.key] or p.default, 0, 10, { default = p.default })
            if ch then
                c.priorities[p.key] = math.floor(v * 10 + 0.5) / 10
                Store.touch()
            end
        end
    end)
end

local function draw_stats()
    local c = Store.cfg()
    local data = Bot.stats.data()
    kit.columns({ 1, 2 }, function(col)
        if col == 1 then
            kit.card("Breaks", function()
                local b = c.breaks
                W.toggle(b, "enabled", "Take breaks", "Waits in the hideout after a map")
                W.number(b, "play_minutes", "Play for", { min = 10, max = 600, unit = "min" })
                W.number(b, "break_minutes", "Break for", { min = 1, max = 240, unit = "min" })
                W.number(b, "jitter", "Random spread", { min = 0, max = 50, unit = "%" })
                local left = Bot.stats.next_break_in(core.get_update_time())
                if b.enabled and left and Bot.running then kit.kv("Next break in", W.fmt_time(left / 1000)) end
            end)
            kit.card("Totals", function()
                local t = data.total
                kit.kv("Maps", t.maps)
                kit.kv("Time", W.fmt_time(t.seconds))
                kit.kv("Kills", t.kills)
                kit.kv("Items picked", t.loot)
                kit.kv("Value picked", string.format("%.2f div", t.value))
                kit.kv("Deaths", t.deaths)
                if kit.button("Reset statistics", { kind = "danger", icon = W.icon("trash-2") }) then Bot.stats.reset() end
            end)
        else
            kit.card("Last maps", function()
                local rows = {}
                for i = 1, math.min(25, #data.maps) do
                    local m = data.maps[i]
                    rows[#rows + 1] = { m.name, W.fmt_time(m.seconds), m.kills, m.loot, string.format("%.2f", m.value or 0), m.deaths,
                        { tostring(m.reason), m.reason == "map done" and "good" or "warning" } }
                end
                if #rows == 0 then
                    kit.empty(W.icon("bar-chart-3") or "map", "No maps yet", "Finished maps show up here.")
                else
                    kit.table("bot_maps", { "Map", "Time", "Kills", "Loot", "Div", "Deaths", "Left because" }, rows, { weights = { 3, 1, 1, 1, 1, 1, 2 } })
                end
            end)
        end
    end)
end

local function draw_debug()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Task candidates", function()
                local rows = {}
                for i = 1, math.min(18, #Tasks.proposals) do
                    local t = Tasks.proposals[i]
                    rows[#rows + 1] = { (Tasks.current and Tasks.current.key == t.key) and { t.label, "accent" } or t.label, t.module.id, string.format("%.1f", t.score) }
                end
                kit.table("bot_tasks", { "Task", "Module", "Score" }, rows, { weights = { 4, 2, 1 } })
                kit.kv("Last result", tostring(Tasks.note or "-"))
                kit.kv("Movement", Move.status)
                kit.kv("Last game action", tostring(Move.last_action or "-"))
                kit.kv("Blacklisted", tostring((function() local n = 0 for _ in pairs(Tasks.blacklist) do n += 1 end return n end)()))
            end)
        else
            kit.card("Event log", function()
                for i = 1, math.min(25, #Bot.events) do
                    local e = Bot.events[i]
                    kit.text(os.date("%H:%M:%S", e.at) .. "  " .. e.text, { mono = true })
                end
            end)
        end
    end)
end

function UI.workspace()
    local theme = core.ui.theme()
    header(theme)
    kit.space(6)
    if Bot.ui_page then
        tab = Bot.ui_page
        Bot.ui_page = nil
    end
    local _, t = kit.tabs("bot_tabs", TABS, tab)
    tab = t
    kit.space(4)
    if tab == 1 then draw_home(theme)
    elseif tab == 2 then draw_modules(theme)
    elseif tab == 3 then draw_loot()
    elseif tab == 4 then draw_stash()
    elseif tab == 5 then draw_atlas()
    elseif tab == 6 then draw_combat()
    elseif tab == 7 then draw_priorities()
    elseif tab == 8 then draw_stats()
    else draw_debug() end
    Store.flush()
end

local hud = nil

function UI.render(theme)
    local exped = Bot.by_id.expedition
    if exped and exped.overlay then
        local ok, err = pcall(exped.overlay, theme)
        if not ok and exped.overlay_error ~= tostring(err) then
            exped.overlay_error = tostring(err)
            core.log_warning("Bot: expedition overlay: " .. tostring(err))
        end
    end
    if not Bot.running then return end
    hud = hud or core.hud.panel({ id = "copilot_bot", title = "Map Bot", x = 24, y = 120, width = 260 })
    hud:value("Status", Bot.status)
    local cur = Tasks.current
    hud:value("Task", cur and cur.label or "-")
    local m = Bot.map
    if m then
        local c = Store.cfg().clearing
        local elapsed = (core.get_update_time() - m.started) / 1000
        if c.time_limit > 0 then
            hud:meter("Time", math.min(1, elapsed / (c.time_limit * 60)), { text = W.fmt_time(elapsed) })
        else
            hud:value("Time", W.fmt_time(elapsed))
        end
        local clear = Bot.by_id.clear
        if clear then hud:meter("Explored", clear.explored(), { text = string.format("%d%%", math.floor(clear.explored() * 100)) }) end
    end
    local wp = core.render.world()
    if not wp then return end
    if Move.path and #Move.path > 1 then
        local me = core.object_manager.get_local_player()
        local pos = me and me:get_position()
        if pos then
            local first = Move.nearest_index(pos, Move.path)
            local near = {}
            for i = first, math.min(#Move.path, first + 80), 2 do near[#near + 1] = Move.path[i] end
            if #near > 1 then
                wp:path(near, { grid = true, width = 6, glow = 8, gradient = { { 255, 255, 255, 170 }, theme.accent }, flow = 300, flow_length = 90, fade_ends = 0.25 })
            end
        end
    end
    if cur and cur.cell then
        local w = core.nav.grid_to_world(cur.cell.x, cur.cell.y)
        if w then
            wp:ring(w.x, w.y, 60, { width = 5, glow = 14, color = theme.accent })
            wp:text(w.x, w.y, cur.label, { size = 14, font = "semibold", color = theme.accent, lift = 160 })
        end
    end
    local loot = Bot.by_id.loot
    if loot and Store.module("loot").overlay then
        for _, f in ipairs(loot.visible()) do
            local w = core.nav.grid_to_world(f.x, f.y)
            if w then wp:ring(w.x, w.y, 25, { width = 3, glow = 6, color = { 255, 210, 90, 200 } }) end
        end
    end
end

return UI
