local Bot = require("bot.init")
local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local D = require("draw")

local G = {}

local kit = require("kit")
local faded = D.faded

local ORDER = {
    { "Every map", {
        looting = "Loot", clear_boss = "Map boss", clear_rares = "Rare monsters", clear_nearby = "Monsters close by", clear_explore = "Exploring",
        doors = "Doors", transitions = "Stairs and passages", checkpoints = "Checkpoints", waypoints = "Waypoints", specials = "Map tasks",
    } },
    { "Extras", {
        chests = "Chests", strongbox = "Strongboxes", breakables = "Breakable things", shrines = "Shrines", essence = "Essences", exiles = "Rogue Exiles",
        spirits = "Tormented Spirits", monoliths = "Runed Monoliths", revive = "Reviving friends", story = "Story steps",
    } },
    { "Breach and Delirium", {
        breach = "Breaches", breach_mob = "Breach monsters", breach_chest = "Breach chests", breach_hive = "Hives", delirium = "Delirium Mirror",
    } },
    { "Ritual and Expedition", {
        ritual = "Ritual altars", ritual_explore = "Searching altars", expedition = "Expedition", expedition_leftover = "Expedition leftovers",
    } },
    { "Abyss", {
        abyss = "Pits", abyss_boss = "Abyss boss", abyss_chest = "Abyss chests", abyss_depths = "Abyssal Depths", abyss_explore = "Searching pits",
    } },
    { "Vaal Beacons", { vaal = "Beacons", vaal_chests = "Vaal chests", vaal_explore = "Searching beacons" } },
    { "Wildwood", {
        wildwood_enter = "Entrance", wildwood_wisps = "Wisps", wildwood_spirits = "Light Spirits", wildwood_omens = "Omen altars", wildwood_objective = "Searching the goal",
    } },
    { "Remnants", {
        remnant_grim = "Grim Remnants", remnant_mana = "Mana Remnants", remnant_life = "Life Remnants", remnant_infusion = "Infusion Remnants", remnant_chayula = "Flames of Chayula",
    } },
}
local OTHER = "Other"
local TOP, NORMAL = 6, 1
local TOP_H = 40
local TASK_ROWS, EVENT_ROWS, EVENTS = 12, 25, 6
local RESET = {
    "combat_key", "combat_mode", "travel_key", "travel_mode", "rotation_key",
    "target_mode", "range", "sticky", "los", "attackable", "pack", "pack_radius", "pack_mode", "pack_beats",
    "rotation_mode", "auto_swap", "hideout", "background", "key_fallback", "use_combos", "debug_log",
    "overlay", "overlay_combat", "overlay_x", "overlay_y", "overlay_width", "hud", "range_circle", "target_circle",
}

local confirm = false
local order = nil

local function start_card(s, m)
    kit.card("Starting and going on", function()
        W.toggle(m, "continuous", "Start by itself", "In the game and 3 minutes after an error")
        kit.reveal("continuous", m.continuous == true, function()
            kit.text("Maps also run without a tablet when yours are used up. Your start and stop key turns this off again.", { muted = true })
        end)
        W.toggle(m, "auto_login", "Log in again", "Up to 3 tries, needs the game in front")
        W.toggle(m, "background", "Bot runs in the background", "While you use another window")
        W.setting_toggle(s.background, "Combat in the background", "Keeps fighting while this page is open")
        W.toggle(m, "mouse_fallback", "Bot may use your mouse", "Only when nothing else works")
    end)
end

local function break_card(b)
    kit.card("Breaks", function()
        W.toggle(b, "enabled", "Take breaks", "Waits in the hideout after a map")
        kit.reveal("breaks", b.enabled == true, function()
            W.number(b, "play_minutes", "Play for", { min = 10, max = 600, unit = "min" })
            W.number(b, "break_minutes", "Then rest for", { min = 1, max = 240, unit = "min" })
            W.number(b, "jitter", "Vary it by", { min = 0, max = 50, unit = "%" })
            local left = Bot.running and Bot.stats.next_break_in(core.get_update_time())
            if left then kit.kv("Next break in", W.fmt_time(left / 1000)) end
        end)
    end)
end

local function by_label(a, b)
    return a.label < b.label
end

local function build_order()
    order = { groups = {}, all = {} }
    local place = {}
    for i, g in ipairs(ORDER) do
        for key, label in pairs(g[2]) do place[key] = { i, label } end
    end
    for _, m in ipairs(Bot.modules) do
        for _, p in ipairs(m.priorities or {}) do
            local at = place[p.key] or { #ORDER + 1, p.label }
            local row = { key = p.key, label = at[2], default = p.default, module = m }
            order.groups[at[1]] = order.groups[at[1]] or {}
            table.insert(order.groups[at[1]], row)
            order.all[#order.all + 1] = row
        end
    end
    for i = 1, #ORDER + 1 do
        if order.groups[i] then table.sort(order.groups[i], by_label) end
    end
end

local function top_rows(c)
    if order.changes == Store.changes and order.cfg == c then return order.top end
    local list = {}
    for _, r in ipairs(order.all) do
        local value = c.priorities[r.key] or r.default
        if value > NORMAL and Bot.enabled(r.module) then list[#list + 1] = { label = r.label, value = value } end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.label < b.label
    end)
    order.changes, order.cfg, order.top = Store.changes, c, list
    return list
end

local function draw_top(theme, c)
    local list = top_rows(c)
    if #list == 0 then return end
    kit.text("Right now these come before the rest:", { muted = true })
    kit.grid(math.min(TOP, #list), function(i)
        local r = list[i]
        kit.canvas(nil, TOP_H, function(p)
            local w, h = p:size()
            p:rect(0, 0, w, h, { color = { 0, 0, 0, 40 }, rounding = 9, border = faded(theme.muted, 40), border_width = 1 })
            p:text(12, h / 2 - 9, D.fit(p, r.label, w - 58, { size = 13 }), { size = 13, color = theme.text })
            p:text(w - 12, h / 2 - 9, string.format("%g", r.value), { size = 13, font = "semibold", color = theme.accent, align = "right" })
        end)
    end, { min = 150, gap = 8 })
end

local function sliders(c, rows)
    for _, r in ipairs(rows) do
        local ch, v = kit.slider(r.label, c.priorities[r.key] or r.default, 0, 10, { default = r.default })
        if ch then
            c.priorities[r.key] = math.floor(v * 10 + 0.5) / 10
            Store.touch()
        end
    end
end

local function order_card(theme, c)
    if not order then build_order() end
    kit.card("What comes first?", function()
        kit.text("A higher number is done earlier. What is close still comes before what is far away.", { muted = true })
        draw_top(theme, c)
        Parts.more("order", "Change the numbers", function()
            local shown = {}
            for i = 1, #ORDER + 1 do
                if order.groups[i] then shown[#shown + 1] = i end
            end
            kit.columns({ 1, 1 }, function(col)
                for n, i in ipairs(shown) do
                    if (n + 1) % 2 + 1 == col then
                        kit.section(ORDER[i] and ORDER[i][1] or OTHER)
                        sliders(c, order.groups[i])
                    end
                end
            end)
            if kit.button("Back to standard", { kind = "ghost", icon = "refresh-cw" }) then
                for _, r in ipairs(order.all) do c.priorities[r.key] = r.default end
                Store.touch()
            end
        end)
    end)
end

local function events(from, to)
    for i = from, math.min(to, #Bot.events) do
        local e = Bot.events[i]
        kit.text(os.date("%H:%M:%S", e.at) .. "  " .. e.text, { mono = true, muted = i > 1 })
    end
end

local function plan()
    local rows, blocked = {}, 0
    for i = 1, math.min(TASK_ROWS, #Tasks.proposals) do
        local t = Tasks.proposals[i]
        rows[i] = { (Tasks.current and Tasks.current.key == t.key) and { t.label, "accent" } or t.label, t.module.name, string.format("%.1f", t.score) }
    end
    for _ in pairs(Tasks.blacklist) do blocked += 1 end
    if #rows > 0 then
        kit.table("bot_tasks", { "What it could do next", "Part", "Score" }, rows, { weights = { 4, 2, 1 } })
    else
        kit.text("Its next steps show up here while it is in a map.", { muted = true })
    end
    kit.kv("Last result", tostring(Tasks.note or "-"))
    kit.kv("Movement", Move.status)
    kit.kv("Last game action", tostring(Move.last_action or "-"))
    kit.kv("Given up for now", blocked)
    local clear = Bot.by_id.clear
    if Bot.map and clear then
        local floor, unexplored = clear.floor()
        kit.kv("Floor", tostring(floor or "?") .. (unexplored and ", parts left to explore" or ", fully explored"))
    end
end

local function log_card()
    kit.card("What the bot did", function()
        if #Bot.events == 0 then kit.text("Nothing yet. Every start, map and stop is noted here.", { muted = true }) end
        events(1, EVENTS)
        if #Bot.events > EVENTS then
            Parts.more("log", "Show older", function() events(EVENTS + 1, EVENT_ROWS) end)
        end
        Parts.more("plan", "What it could do next", plan)
    end)
end

local function problem_card(s)
    kit.card("When something does not work", function()
        W.setting_toggle(s.key_fallback, "Press the skill's key", "When the game refuses a direct cast")
        W.setting_toggle(s.debug_log, "Write every cast to the log", "Only for finding problems")
        kit.space(4)
        if not confirm then
            if kit.button("Reset fight settings", { kind = "ghost", icon = "refresh-cw" }) then confirm = true end
            kit.text("Keys, targets and panels go back to standard. Your skills and the bot stay as they are.", { muted = true })
            return
        end
        if kit.button("Really reset", { kind = "danger", icon = "refresh-cw" }) then
            for _, key in ipairs(RESET) do s[key]:set(s[key]:default()) end
            confirm = false
        end
        kit.same_line()
        if kit.button("Keep them", { kind = "ghost" }) then confirm = false end
    end)
end

function G.draw(theme, ctx)
    local c = Store.cfg()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            start_card(ctx.s, c.movement)
        else
            break_card(c.breaks)
            problem_card(ctx.s)
        end
    end)
    order_card(theme, c)
    log_card()
end

return G
