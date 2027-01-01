local Bot = require("bot.init")
local Store = require("bot.store")
local Atlas = require("bot.atlas")
local King = require("bot.king")
local Leveling = require("bot.leveling")
local Favours = require("bot.favours")
local Overlay = require("bot.overlay")
local Pictures = require("bot.pictures")
local Stash = require("bot.modules.stash")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local Nav = require("nav")
local D = require("draw")

local H = {}

local kit = require("kit")
local faded = D.faded

local MANUAL = "Manual Map Clearer"
local EXPEDITION = "Expedition Farmer"
local BOSS = { unknown = "Not found yet", none = "This map has none", alive = "Alive", dead = "Dead" }
local PHASES = { map = "In a map", town = "Between maps", ["break"] = "Taking a break" }
local STOPPED_BY_YOU = { hotkey = true, harness = true, ["scheduled stop"] = true }
local GOAL_MODULE = {
    [Atlas.RITUAL_FARMER] = "ritual", [Atlas.BREACH_FARMER] = "breach", [Atlas.ABYSS_FARMER] = "abyss",
    [Atlas.HIDEOUT_HUNTER] = "playerhideout",
}
local GOAL_TABLETS = {
    [Atlas.RITUAL_FARMER] = { on = "ritual_tablets", own = "ritual_tablet_own", name = "Ritual" },
    [Atlas.BREACH_FARMER] = { on = "breach_tablets", own = "breach_tablet_own", name = "Breach", count = "breach_tablet_count" },
    [Atlas.ABYSS_FARMER] = { on = "abyss_tablets", own = "abyss_tablet_own", name = "Abyss", count = "abyss_tablet_count" },
}
local TAB_CHOICES = {
    { "device", "waystone_tabs", "waystones" }, { "device", "tablet_tabs", "tablets" },
    { "stash", "dump_tabs", "loot" }, { "stash", "currency_tabs", "currency" },
}
local REFRESH_MS = 3000
local BLOCKED_MS = 5000
local HERO_H, RATES_W = 104, 270
local EVENT_H, EVENTS, OLD_EVENTS = 26, 5, 15
local FAVOURS = 4
local HOLD_KEYS = 2

local view = { at = -math.huge, setup = {}, problems = {} }
local blocked = { why = nil, since = nil }

local function capital(text)
    return (tostring(text):gsub("^%l", string.upper))
end

local function plural(n, word)
    return n .. " " .. word .. (n == 1 and "" or "s")
end

local function goal_look()
    local name = Store.module("device").strategy or "Default"
    return require("bot.pages.goal").LOOKS[name] or { title = name, text = Atlas.TEXT[name] or "" }
end

local function style_look()
    local name = Store.cfg().strategy
    return require("bot.pages.inmap").LOOKS[name] or { title = name, text = "" }
end

local function tab_names(text)
    local names = Stash.list_of(text)
    if #names == 0 then return nil end
    for i, n in ipairs(names) do names[i] = tostring(n) end
    return (#names == 1 and "tab " or "tabs ") .. table.concat(names, ", ")
end

local function setup_goal(rows)
    local look = goal_look()
    rows[#rows + 1] = { title = "Goal: " .. look.title, text = look.text, page = "goal" }
end

local function leave_text(cl)
    local when = {}
    if cl.require_completed then when[#when + 1] = "when the objectives are done" end
    if (cl.explore_pct or 0) > 0 then when[#when + 1] = "after exploring " .. cl.explore_pct .. "%" end
    local minutes = Bot.time_limit()
    if minutes > 0 then when[#when + 1] = "after " .. minutes .. " min at the latest" end
    if #when == 0 then return "Leaves when nothing is left to do" end
    return "Leaves " .. table.concat(when, ", ")
end

local function setup_style(rows)
    rows[#rows + 1] = { title = "Play style: " .. style_look().title, text = leave_text(Store.cfg().clearing), page = "inmap" }
end

local function chosen_specs()
    local out = {}
    for _, sp in ipairs(Bot.mcfg("device").specs or {}) do
        if sp.enabled ~= false then out[#out + 1] = sp end
    end
    return out
end

local function setup_waystones(rows)
    local dm = Store.module("device")
    if dm.strategy == MANUAL then
        rows[#rows + 1] = { title = "Waystones: not needed", text = "You open the maps yourself", page = "waystones" }
        return
    end
    local specs, tiers = chosen_specs(), {}
    for i = 1, math.min(3, #specs) do tiers[i] = tostring(specs[i].tiers) end
    local title = #specs == 0 and "Waystones: none chosen" or "Waystones: tier " .. table.concat(tiers, ", then ") .. (#specs > 3 and " and more" or "")
    local from = tab_names(dm.waystone_tabs)
    rows[#rows + 1] = { title = title, text = "Taken from " .. (from and "stash " .. from or "every map tab in your stash"), page = "waystones" }
end

local function filled(list)
    local n = 0
    for _, t in ipairs(list or {}) do
        if t.enabled then n += 1 end
    end
    return n
end

local function tablet_need(dm)
    if dm.strategy == MANUAL then return nil end
    if King.active() then return King.settings().tablet_own == true and "your choice for " .. King.NAME or "Ritual" end
    local own = GOAL_TABLETS[dm.strategy]
    if own and dm[own.on] ~= false and dm[own.own] == true then return "your choice for " .. own.name end
    if own and dm[own.on] ~= false then return own.count and "up to " .. (dm[own.count] or 1) .. " " .. own.name or own.name end
    if dm.strategy == EXPEDITION and (dm.exp_way_own == true or dm.exp_grand_own == true) then return "own rules for Expedition" end
    local n = filled(dm.tablets)
    return n > 0 and plural(n, "slot") .. " filled" or nil
end

local function setup_tablets(rows)
    local dm = Store.module("device")
    local need, from = tablet_need(dm), tab_names(dm.tablet_tabs)
    rows[#rows + 1] = {
        title = "Tablets: " .. (need or "none"), page = "tablets",
        text = not need and "Maps run without tablets" or "Taken from " .. (from and "stash " .. from or "your inventory"),
    }
end

local function setup_loot(rows)
    local mc = Store.module("loot")
    if mc.enabled == false then
        rows[#rows + 1] = { title = "Loot: off", text = "The bot picks up nothing", page = "loot" }
        return
    end
    local n = 0
    for _, r in ipairs(mc.rules or {}) do
        if r.enabled ~= false then n += 1 end
    end
    local also = {}
    if mc.uniques_all then also[#also + 1] = "every unique" end
    if (mc.min_value or 0) > 0 then also[#also + 1] = string.format("all from %g div", mc.min_value) end
    if mc.gold_pickup then also[#also + 1] = "gold" end
    local text = #also > 0 and "Also takes " .. table.concat(also, " and ") or "Takes only what fits your rules"
    rows[#rows + 1] = { title = "Loot: " .. (n == 0 and "no rules" or plural(n, "rule")), text = text .. (mc.apply_filter and ", if your loot filter shows it" or ""), page = "loot" }
end

local function setup_stash(rows)
    local mc = Store.module("stash")
    if mc.enabled == false then
        rows[#rows + 1] = { title = "Stash: off", text = "Your loot stays in your inventory", page = "stash" }
        return
    end
    local into = tab_names(mc.dump_tabs)
    local ways, tablets = mc.keep_waystones or 0, mc.keep_tablets or 0
    rows[#rows + 1] = {
        title = into and "Stash: loot goes into " .. into or "Stash: no tab chosen", page = "stash",
        text = ways + tablets == 0 and "Waystones and tablets go into the stash too" or "Keeps " .. plural(ways, "waystone") .. " and " .. plural(tablets, "tablet") .. " with you",
    }
end

local function setup_story(rows)
    local mc = Store.module("story")
    local reach = tonumber(mc.fight_distance) or 0
    rows[#rows + 1] = { title = "Playing: the story", text = "Fights from " .. (reach == 0 and "a distance that fits your skills" or plural(reach, "cell")) .. ", stops after " .. plural(mc.deaths or 0, "death"), page = "story" }
    rows[#rows + 1] = {
        title = mc.guide and "Leveling guide: " .. tostring(Leveling.guide().name) or "Leveling guide: none", page = "story",
        text = mc.guide and "Takes care of passives, gear and gems" or "Passives, gear and gems are up to you",
    }
    rows[#rows + 1] = { title = "Passive points: " .. (mc.guide and mc.guide_passives and "spent for you" or "up to you"), text = "Look at your tree and change the plan", page = "tree" }
end

local function read_setup()
    local rows = {}
    if Bot.story_on() then
        setup_story(rows)
    else
        setup_goal(rows)
        setup_style(rows)
        setup_waystones(rows)
        setup_tablets(rows)
    end
    setup_loot(rows)
    setup_stash(rows)
    return rows
end

local function rotation_problem(add, ctx)
    local ready = 0
    for _, r in ipairs(ctx.config.rotations) do
        for _, item in ipairs(r.skills) do
            if item.enabled ~= false then ready += 1 end
        end
    end
    if ready == 0 then add("No skills chosen", "Pick the skills it should cast", "skills") end
end

local function blocked_problem(add, ctx, now)
    if blocked.why ~= ctx.blocked then blocked.why, blocked.since = ctx.blocked, now end
    local why = blocked.why
    if not why then return end
    if why:find("^disabled") or why:find("^inproc_disabled") then
        add("The game takes no more actions", "Restart Path of Exile to fix it", "general")
    elseif not ctx.combat_on or now - blocked.since < BLOCKED_MS then
        return
    elseif why == "skill not on the skill bar" then
        add("A skill is not on your skill bar", "Put it on the bar in the game or remove it here", "skills")
    else
        add("Your skills are not cast right now", "The game refuses them: " .. why:gsub("_", " "), "general")
    end
end

local function key_problems(add, s)
    if (Store.cfg().hotkey or 0) == 0 then add("No key to start and stop the bot", "Choose one to stop it at any time", "controls") end
    if s.combat_mode:get() < HOLD_KEYS and s.combat_key:get() == 0 then add("No key for Combat", "Without it your skills only cast while the bot runs", "controls") end
end

local function goal_problems(add)
    local dm = Store.module("device")
    if dm.strategy == MANUAL then return end
    if dm.enabled == false then add("It does not open new maps", "Opening the next map is turned off", "goal") end
    local m = Bot.by_id[GOAL_MODULE[dm.strategy]]
    if m and not Bot.enabled(m) then add(m.name .. " is turned off", "Your goal needs it, turn it on", "content", false, m.id) end
    if #chosen_specs() == 0 then add("No waystones chosen", "Without them it cannot open a map", "waystones") end
    if tablet_need(dm) and not tab_names(dm.tablet_tabs) then add("No stash tab for tablets", "Only those in your inventory are used", "stash") end
end

local function path_problem(add, now)
    if not King.active() then return end
    local nodes, read = King.line(now)
    if read and #nodes == 0 then add("No path for the Head of the King", King.auto() and "It attaches your next head first, without a head it stops" or "Until you have one it runs normal Ritual maps", "goal", true) end
    if #nodes > 0 and Atlas.king_note then add("The path of your head is blocked", Atlas.king_note, "goal") end
end

local function stash_problems(add)
    local mc = Store.module("stash")
    if mc.enabled ~= false and not tab_names(mc.dump_tabs) then add("No stash tab for your loot", "Choose where it puts everything", "stash") end
    local names = W.stash_tabs()
    if #names == 0 then
        add("Your stash is not known yet", "Open it once in the game", "stash", true)
        return
    end
    local known = {}
    for _, n in ipairs(names) do known[n:lower()] = true end
    for _, c in ipairs(TAB_CHOICES) do
        for _, n in ipairs(Stash.list_of(Store.module(c[1])[c[2]])) do
            if type(n) == "string" and not known[n:lower()] then add("Stash tab \"" .. n .. "\" was not found", "It is chosen for your " .. c[3], "stash") end
        end
    end
end

local function read_problems(ctx, now)
    local out = {}
    local function add(title, text, page, mild, part)
        out[#out + 1] = { title = title, text = text, page = page, mild = mild, part = part }
    end
    rotation_problem(add, ctx)
    blocked_problem(add, ctx, now)
    key_problems(add, ctx.s)
    if not Bot.story_on() then
        goal_problems(add)
        path_problem(add, now)
    end
    stash_problems(add)
    return out
end

local function refresh(ctx)
    local now, c = core.get_update_time(), Store.cfg()
    local goal = Store.module("device").strategy
    if now - view.at < REFRESH_MS and view.changes == Store.changes and view.cfg == c and view.style == c.strategy and view.goal == goal then return end
    view.at, view.changes, view.cfg, view.style, view.goal = now, Store.changes, c, c.strategy, goal
    view.setup, view.problems = read_setup(), read_problems(ctx, now)
end

local function idle_state()
    local reason = tostring(Bot.status):match("^stopped: (.+)$")
    if reason and not STOPPED_BY_YOU[reason] then
        return { over = "Stopped by itself", title = "The bot stopped", sub = capital(reason), icon = "triangle-alert", mood = "warning" }
    end
    local sub
    if Bot.story_on() then
        sub = "Press Start and it plays the campaign with this character."
    elseif Store.module("device").strategy == MANUAL then
        sub = "Press Start and open a map yourself. It clears the map for you."
    else
        sub = "Press Start in your hideout or in a map. It opens and clears one map after the other."
    end
    return { over = "The bot is off", title = #view.problems == 0 and "Ready to start" or "Almost ready", sub = sub, icon = "power", picture = Bot.story_on() and "book" or goal_look().picture }
end

local function state()
    if not Bot.running then return idle_state() end
    local now = Overlay.describe()
    now.over = "The bot is running" .. (PHASES[Bot.phase] and "  -  " .. PHASES[Bot.phase] or "")
    return now
end

local function rate(p, right, value, label, theme)
    p:text(right, 28, value, { size = 24, font = "bold", color = theme.text, align = "right" })
    p:text(right, 60, label, { size = 11.5, color = theme.muted, align = "right" })
end

local function draw_rates(p, theme)
    local w, h = p:size()
    local x = w - RATES_W
    local over, hit = p:hit(x, 14, RATES_W - 14, h - 28)
    if over then p:rect(x, 14, RATES_W - 14, h - 28, { color = faded(theme.muted, 30), rounding = 10 }) end
    p:line(x, 22, x, h - 22, { thickness = 1, color = faded(theme.muted, 70) })
    local maps, value = Bot.stats.per_hour()
    rate(p, x + 112, string.format("%.1f", maps), "maps per hour", theme)
    rate(p, w - 30, string.format("%.1f", value), "Divines per hour", theme)
    return hit
end

local function hero(theme)
    local st = state()
    local color = st.mood and theme[st.mood] or Bot.running and theme.success or theme.accent
    local rates = not Bot.story_on()
    local open = false
    kit.canvas(nil, HERO_H, function(p)
        local w, h = p:size()
        p:rect(0, 0, w, h, { gradient = { faded(color, 58), faded(color, 10) }, rounding = 14 })
        p:rect(0, 0, w, h, { color = { 0, 0, 0, 0 }, rounding = 14, border = faded(color, 120), border_width = 1 })
        p:rect(18, 18, 68, 68, { color = { 0, 0, 0, 70 }, rounding = 16, border = faded(color, 90), border_width = 1 })
        Pictures.draw(p, 26, 26, 52, st.picture, st.icon, color)
        local room = w - 124 - (rates and RATES_W or 0)
        p:circle(109, 25, 4, { color = Bot.running and theme.success or st.mood and color or theme.muted })
        p:text(120, 17, st.over, { size = 12, font = "semibold", color = theme.text2 })
        p:text(104, 35, D.fit(p, st.title, room, { size = 23, font = "bold" }), { size = 23, font = "bold", color = theme.text })
        p:text(104, 70, D.fit(p, st.sub, room, { size = 13 }), { size = 13, color = theme.text2 })
        open = rates and draw_rates(p, theme)
    end)
    if open then Nav.open("statistics") end
    kit.space(6)
end

local function problem_card(theme)
    local list = view.problems
    if #list == 0 then return end
    kit.card(#list == 1 and "One thing needs your attention" or #list .. " things need your attention", function()
        kit.grid(#list, function(i)
            local r = list[i]
            Parts.link(r.title, r.text, r.page, r.part, { icon = r.mild and "info" or "triangle-alert", color = r.mild and theme.info or theme.warning })
        end, { min = 330, gap = 8 })
    end)
end

local function setup_card()
    kit.card(Bot.story_on() and "What it will do" or "Your setup", function()
        for _, r in ipairs(view.setup) do Parts.link(r.title, r.text, r.page) end
    end)
end

local function last_map_card(theme)
    local m = Bot.stats.data().maps[1]
    kit.card(m and "Your last map" or "Current map", function()
        if not m then
            kit.empty("map", "No map yet", "Your first map shows up here.")
            return
        end
        kit.kv("Map", tostring(m.name))
        kit.kv("Time", W.fmt_time(m.seconds))
        kit.kv("Kills", plural(m.kills or 0, "monster"))
        kit.kv("Loot", (m.loot or 0) == 0 and "Nothing" or string.format("%s, worth %.2f div", plural(m.loot, "item"), m.value or 0))
        kit.kv("Left because", m.reason and capital(m.reason) or "-", { color = m.reason == "map done" and theme.success or nil })
    end)
end

local function map_card(theme)
    local m = Bot.map
    if not m then return last_map_card(theme) end
    kit.card("Current map", function()
        local clear = Bot.by_id.clear
        kit.columns({ 1, 2 }, function(col)
            if col == 1 then
                kit.ring(clear and clear.explored() or 0, { size = 92, caption = "explored", color = theme.accent })
                return
            end
            kit.kv("Map", tostring(m.name))
            kit.kv("Time", W.fmt_time((core.get_update_time() - m.started) / 1000))
            if clear then
                local boss = clear.boss_state()
                kit.kv("Boss", BOSS[boss] or boss, { color = boss == "dead" and theme.success or nil })
            end
            kit.kv("Kills", m.kills .. " (" .. m.rare_kills .. " rare)")
            kit.kv("Items picked up", m.loot)
        end)
    end)
end

local function story_card(theme)
    kit.card("Your story", function()
        local story, now = Bot.by_id.story, core.get_update_time()
        story.refresh(Store.module("story"))
        local done, total, step = story.progress(now)
        kit.columns({ 1, 2 }, function(col)
            if col == 1 then
                kit.ring(total > 0 and done / total or 0, { size = 104, caption = done .. " of " .. total, color = theme.accent })
                return
            end
            kit.kv("Act", story.act().act)
            local b = step and story.brief(now)
            if not b then
                kit.text("Every step of this act is done.", { muted = true })
                return
            end
            kit.kv("Kind", b.side and "Side quest" or "Main story", { color = b.side and theme.warning or theme.accent })
            if b.reward then kit.kv("Reward", b.reward) end
            if b.next then kit.kv("After that", b.next) end
        end)
        if step then kit.text("Now: " .. step.name, { color = theme.text }) end
    end)
end

local function event_rows(theme, from, to)
    kit.canvas(nil, (to - from + 1) * EVENT_H, function(p)
        local w = p:size()
        for i = from, to do
            local e, y = Bot.events[i], (i - from) * EVENT_H
            if i < to then p:line(5, y + 13, 5, y + 13 + EVENT_H, { thickness = 1, color = faded(theme.muted, 60) }) end
            p:circle(5, y + 12, 3.5, { color = i == 1 and theme.accent or theme.muted })
            p:text(18, y + 4, os.date("%H:%M", e.at), { size = 13, color = theme.muted })
            p:text(64, y + 3, D.fit(p, capital(e.text), w - 68, { size = 13 }), { size = 13, color = i == 1 and theme.text or theme.text2 })
        end
    end)
end

local function event_card(theme)
    kit.card("What happened", function()
        local n = #Bot.events
        if n == 0 then
            kit.text("Nothing yet. Every start, map and stop is noted here.", { muted = true })
            return
        end
        event_rows(theme, 1, math.min(EVENTS, n))
        if n > EVENTS then
            Parts.more("events", "Show older", function() event_rows(theme, EVENTS + 1, math.min(OLD_EVENTS, n)) end)
        end
    end)
end

function H.draw(theme, ctx)
    refresh(ctx)
    hero(theme)
    problem_card(theme)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            setup_card()
        else
            if Bot.story_on() then story_card(theme) else map_card(theme) end
            event_card(theme)
        end
    end)
    if not Bot.story_on() then Favours.card(FAVOURS, true) end
end

return H
