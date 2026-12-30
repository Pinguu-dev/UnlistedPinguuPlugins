local Bot = require("bot.init")
local Store = require("bot.store")
local King = require("bot.king")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local Atlas = require("bot.atlas")
local HuntView = require("bot.huntview")
local Items = require("bot.items")
local Pictures = require("bot.pictures")
local Content = require("bot.pages.content")
local W = require("bot.widgets")
local D = require("draw")

local O = {}

local faded, fit = D.faded, D.fit

local WIDTH = 330
local GOALS_MS = 1000
local MAX_GOALS = 5
local LOOT_ROWS = 3
local FRESH_S = 6
local STOPPED_MS = 60000
local BREAK_SOON_MS = 600000
local LATE = 0.8
local HOLD_MS = 700
local LONG_REASON = 42

local VERBS = {
    { "^Kill mob$", "Fighting what is close" }, { "^Kill unique$", "Fighting the boss" }, { "^Kill rare$", "Fighting a rare monster" },
    { "^Kill rare ", "Fighting " }, { "^Kill ", "Fighting " }, { "^Looting ", "Picking up " }, { "^Looting$", "Picking up loot" }, { "^Loot ", "Picking up " },
    { "^Explore boss hint tile", "Looking for the boss" }, { "^Explore ", "Exploring " }, { "^Explore$", "Exploring the map" },
    { "^Go to ", "Going to " }, { "^Open ", "Opening " }, { "^Start ", "Starting " }, { "^Clear ", "Clearing " }, { "^Talk ", "Talking " },
    { "^Enter ", "Entering " }, { "^Leave ", "Leaving " }, { "^Collect ", "Collecting " }, { "^Activate ", "Activating " }, { "^Use ", "Using " },
    { "^Take ", "Taking " }, { "^Walk ", "Walking " }, { "^Trigger ", "Triggering " }, { "^Pull ", "Pulling " }, { "^Fire ", "Firing " },
    { "^Wait ", "Waiting " }, { "^Prepare ", "Preparing " }, { "^Handle ", "Doing the " }, { "^Town run", "Bringing loot to the stash" },
}
local TOWN = {
    device = "Getting the next map ready", stash = "Putting things into the stash", vendor = "Selling junk", merchant = "Working on the Merchant's Tab",
    exchange = "Trading currency", guildrestock = "Refilling from the guild stash", reforge = "Reforging spare waystones", hideout = "Talking to NPCs",
    omens = "Switching on omens", questitems = "Reading an Atlas book", well = "Refilling at the well", vaaltemple = "Building the temple",
}
local LOOKS = {
    story = { picture = "book", icon = "book-open" },
    clear = { picture = "map_node", icon = "swords" }, loot = { picture = "items", icon = "gem" }, device = { picture = "waystone", icon = "map" },
    stash = { picture = "chest", icon = "package" }, vendor = { picture = "gold", icon = "coins" }, merchant = { picture = "divine", icon = "store" },
    exchange = { picture = "exalted", icon = "arrow-left-right" }, guildrestock = { picture = "wisdom", icon = "boxes" }, reforge = { picture = "waystone", icon = "hammer" },
}
local STATES = {
    { "^paused: game not in focus", "Paused", "The game is not in front", "warning" },
    { "^paused", "Paused", nil, "warning" }, { "^waiting: game paused", "Paused", "The game is paused", "warning" },
    { "^waiting: you have", "Your turn", "Goes on when you close the window", "info" },
    { "^dead", "You died", "Coming back", "error" }, { "^loading", "Loading", nil, "info" },
    { "^relogging", "Logging in again", nil, "warning" }, { "^logging in", "Logging in again", nil, "warning" }, { "^cannot log in", "Cannot log in", nil, "error" },
    { "^on a break", "Taking a break", nil, "info" }, { "^leaving: ", "Leaving the map", nil, "info" }, { "^opening a portal", "Leaving the map", "Opening a portal", "info" },
    { "^killing what is left", "Leaving the map", "Killing what is left first", "info" },
    { "^dodging", "Dodging", nil, "warning" }, { "^evading", "Dodging", "Stepping out of danger", "warning" }, { "^leaving the deadly fog", "Dodging", "Out of the deadly fog", "warning" },
    { "^going into the shield", "Sandstorm", "Going into the shield", "warning" }, { "^waiting in the shield", "Sandstorm", "Waiting in the shield", "info" },
    { "^fighting in the shield", "Sandstorm", "Fighting in the shield", "warning" },
    { "^poisoned", "Dodging", "Poisoned or bleeding", "warning" }, { "^taking damage", "Dodging", "Taking damage", "warning" }, { "^losing life", "Dodging", "Losing life", "warning" },
    { "^nothing to do", "Looking around", nil, "info" }, { "^waiting for the map graph", "Looking around", nil, "info" },
    { "^looking for a way on", "Looking for a way on", "Doors and stairs", "info" },
}
local GOAL_TEXT = { ["Map completion mobs killed"] = "Boss killed", ["Rares killed"] = "Rare monsters killed", ["No mobs nearby"] = "Nothing close by" }

local panel = nil
local goals = { map = nil, at = -math.huge, order = {}, by_id = {} }
local by_name = nil
local shown = { at = -math.huge, now = nil }

local function warn_icon()
    return W.icon("triangle-alert") or W.icon("alert-triangle") or "x"
end

local function capital(text)
    return (text:gsub("^%l", string.upper))
end

local function clean(text)
    text = tostring(text):gsub("%b()", ""):gsub("%b[]", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

function O.task_title(label)
    local text = clean(label)
    for _, v in ipairs(VERBS) do
        local out, n = text:gsub(v[1], v[2])
        if n > 0 then return out end
    end
    return text
end

local function look_of(id)
    return LOOKS[id] or Content.LOOKS[id] or {}
end

local function module_by_name(name)
    if not by_name then
        by_name = {}
        for _, m in ipairs(Bot.modules) do by_name[m.name] = m end
    end
    return by_name[name]
end

local function walking_text(task)
    if not task.path or task.unreachable then return "Searching a way" end
    if task.path <= 8 then return "Right here" end
    return math.floor(task.path + 0.5) .. " steps away"
end

local function next_map()
    local device = Bot.by_id.device
    if not device then return nil end
    local _, _, node = device.status()
    return node and node.name and tostring(node.name) or nil
end

function O.describe()
    local status = tostring(Bot.status)
    if not Bot.running then
        return { title = "The bot stopped", sub = capital(status:gsub("^stopped: ", "")), icon = warn_icon(), mood = "warning" }
    end
    local task = Bot.phase == "map" and Tasks.current or nil
    for _, s in ipairs(STATES) do
        if status:find(s[1]) then
            local sub = s[3] or task and "Then: " .. O.task_title(task.label) or status:match("^[^:]+: (.+)$") or status:match("%((.-)%)")
            return { title = s[2], sub = sub and capital(clean(sub)) or "", icon = s[4] == "info" and "clock" or warn_icon(), mood = s[4] }
        end
    end
    if task and status:sub(1, #task.label) == task.label then
        local look = look_of(task.module.id)
        local note = clean((status:sub(#task.label + 1):gsub("^: ", "")))
        return { title = O.task_title(task.label), sub = note ~= "" and capital(note) or walking_text(task), picture = look.picture, icon = look.icon or task.module.icon }
    end
    local name, note = status:match("^(.-): (.*)$")
    local m = module_by_name(name or status)
    if m then
        local look = look_of(m.id)
        return { title = TOWN[m.id] or m.name, sub = note and capital(clean(note)) or next_map() and "Next: " .. next_map() or "", picture = look.picture, icon = look.icon or m.icon }
    end
    return { title = capital(clean(status)), sub = "", icon = "clock" }
end

local function steady(clock)
    if shown.now and shown.read and clock - shown.read < 100 then return shown.now end
    shown.read = clock
    local now = O.describe()
    local old = shown.now
    if old and old.title ~= now.title and clock - shown.at < HOLD_MS then return old end
    if not old or old.title ~= now.title then shown.at = clock end
    shown.now = now
    return now
end

local function update_goals(m, now)
    if m.story then return end
    if goals.map ~= m then goals = { map = m, at = -math.huge, order = {}, by_id = {} } end
    if now - goals.at < GOALS_MS then return end
    goals.at = now
    local list = core.league.get_objectives({ which = "required" })
    if not list then return end
    local open = {}
    for _, x in ipairs(list) do
        open[x.id] = not x.completed
        if not goals.by_id[x.id] then
            goals.by_id[x.id] = { text = x.text and x.text ~= "" and clean(x.text) or tostring(x.id) }
            goals.order[#goals.order + 1] = goals.by_id[x.id]
        end
    end
    for id, g in pairs(goals.by_id) do g.ok = not open[id] end
end

local function checklist(m)
    if m.story then return {} end
    local out = {}
    for _, g in ipairs(goals.order) do out[#out + 1] = g end
    for _, x in ipairs(m.checklist or {}) do
        local objective = x.label == "Map completed" or x.label == "Map completion mobs killed"
        if not (objective and #goals.order > 0) and x.label:sub(1, 8) ~= "Explored" then
            out[#out + 1] = { text = GOAL_TEXT[x.label] or x.label, ok = x.ok, detail = not x.ok and tostring(x.detail or ""):gsub("reachable$", "left") or nil }
        end
    end
    return out
end

local function short_number(n)
    if n >= 10000 then return string.format("%.1fk", n / 1000) end
    return tostring(math.floor(n + 0.5))
end

local function money(div, ex)
    if div >= 1 then return string.format("%.1f div", div) end
    if ex >= 10 then return string.format("%.0f ex", ex) end
    return string.format("%.1f ex", ex)
end

local function draw_head(p, theme, now)
    local w, h = p:size()
    local color = now.mood and theme[now.mood] or theme.success
    p:rect(0, 0, w, h, { gradient = { faded(color, 50), faded(color, 10) }, rounding = 10 })
    p:rect(0, 0, 3, h, { color = color, rounding = 2 })
    p:rect(10, 7, 38, 38, { color = { 0, 0, 0, 110 }, rounding = 8, border = faded(color, 150), border_width = 1 })
    Pictures.draw(p, 13, 10, 32, now.picture, now.icon, color)
    local title = { size = 15, font = "semibold" }
    p:text(58, 7, fit(p, now.title, w - 66, title), { size = 15, font = "semibold", color = theme.text })
    p:text(58, 28, fit(p, now.sub, w - 66, { size = 12 }), { size = 12, color = theme.text2 })
end

local function draw_map(p, theme, m, explored)
    local w = p:size()
    local limit = Bot.time_limit() * 60
    local seconds = (core.get_update_time() - m.started) / 1000
    local late = limit > 0 and seconds > limit * LATE
    local time = W.fmt_time(seconds) .. (limit > 0 and " / " .. W.fmt_time(limit) or "")
    local tw = p:measure(time, { size = 12, font = "mono" })
    p:text(0, 2, fit(p, tostring(m.name), w - tw - 14, { size = 13, font = "semibold" }), { size = 13, font = "semibold", color = theme.text })
    p:text(w, 3, time, { size = 12, font = "mono", color = late and theme.warning or theme.text2, align = "right" })
    p:text(0, 23, "Explored", { size = 11, color = theme.muted })
    p:text(w, 23, math.floor(explored * 100) .. "%", { size = 11, font = "mono", color = theme.muted, align = "right" })
    p:bar(58, 27, w - 98, 6, math.max(0, math.min(1, explored)), { gradient = { theme.accent, theme.accent2 }, track = faded(theme.muted, 50), rounding = 3 })
end

local function draw_goals(p, theme, list)
    local w = p:size()
    for i = 1, math.min(MAX_GOALS, #list) do
        local g, y = list[i], (i - 1) * 19
        if g.ok then
            p:circle(8, y + 9, 7, { color = faded(theme.success, 60) })
            p:icon(3, y + 4, "check", { size = 10, color = theme.success })
        else
            p:circle(8, y + 9, 6, { border = theme.muted, border_width = 1.5 })
        end
        local detail = g.detail or ""
        local dw = detail ~= "" and p:measure(detail, { size = 11 }) + 10 or 0
        p:text(24, y + 1, fit(p, g.text, w - 24 - dw, { size = 12 }), { size = 12, color = g.ok and theme.muted or theme.text })
        if dw > 0 then p:text(w, y + 2, detail, { size = 11, color = theme.muted, align = "right" }) end
    end
end

function O.story_lines(b)
    local lines = {}
    if b.reward then lines[#lines + 1] = { "gift", "Reward: " .. b.reward } end
    if b.way then lines[#lines + 1] = { "map-pin", b.way } end
    if b.next then lines[#lines + 1] = { "arrow-right", "Then: " .. b.next .. (b.next_side and " (side quest)" or b.side and " (main story)" or "") } end
    return lines
end

local function draw_story(p, theme, b, lines)
    local w, h = p:size()
    local color = b.side and theme.warning or theme.accent
    local label = b.side and "SIDE QUEST" or "MAIN STORY"
    local lw = p:measure(label, { size = 10, font = "bold" }) + 14
    p:rect(0, 0, w, h, { color = faded(color, 22), rounding = 8 })
    p:rect(0, 0, 3, h, { color = color, rounding = 2 })
    p:rect(10, 6, lw, 17, { color = faded(color, 70), rounding = 5 })
    p:text(17, 8, label, { size = 10, font = "bold", color = theme.text })
    p:text(w - 8, 8, "Step " .. b.count, { size = 11, color = theme.muted, align = "right" })
    p:text(10, 27, fit(p, b.name, w - 18, { size = 14, font = "semibold" }), { size = 14, font = "semibold", color = theme.text })
    for i, line in ipairs(lines) do
        local y = 31 + i * 18
        p:icon(10, y + 1, W.icon(line[1]) or "check", { size = 12, color = color })
        p:text(28, y, fit(p, line[2], w - 36, { size = 12 }), { size = 12, color = theme.text2 })
    end
end

local function draw_numbers(p, theme, cells)
    local w, h = p:size()
    local each = (w - 6 * (#cells - 1)) / #cells
    for i, c in ipairs(cells) do
        local x = (i - 1) * (each + 6)
        p:rect(x, 0, each, h, { color = { 0, 0, 0, 60 }, rounding = 8 })
        p:text(x + each / 2, 5, fit(p, c[2], each - 6, { size = 14, font = "bold" }), { size = 14, font = "bold", color = c[3] or theme.text, align = "center" })
        p:text(x + each / 2, 24, c[1], { size = 10, color = theme.muted, align = "center" })
    end
end

local function draw_loot(p, theme, now)
    local w = p:size()
    for i = 1, math.min(LOOT_ROWS, #Bot.pickups) do
        local item, y = Bot.pickups[i], (i - 1) * 26
        local fresh = now - item.at < FRESH_S
        if fresh then p:rect(0, y, w, 24, { color = faded(theme.warning, 40), rounding = 6 }) end
        Pictures.draw(p, 3, y + 1, 22, Items.icon(item), "gem", theme.muted)
        local worth = item.value_ex >= 0.1 and money(item.value, item.value_ex) or ""
        local ww = worth ~= "" and p:measure(worth, { size = 11 }) + 12 or 6
        local name = (item.stack > 1 and item.stack .. "x " or "") .. item.name
        p:text(32, y + 4, fit(p, name, w - 32 - ww, { size = 12 }), { size = 12, color = fresh and theme.text or theme.text2 })
        if worth ~= "" then p:text(w - 6, y + 5, worth, { size = 11, color = theme.warning, align = "right" }) end
    end
end

local function notice()
    if Bot.stop_after_map then return "Stops after this map" end
    local loot = Bot.by_id.loot
    if loot and Bot.map and loot.inventory_full() then return "The inventory is full" end
    if Move.native_why then return "The game refuses movement: " .. clean(Move.native_why) end
    local left = Store.cfg().breaks.enabled and Bot.stats.next_break_in(core.get_update_time())
    if left and left > 0 and left < BREAK_SOON_MS then return "Break in " .. math.ceil(left / 60000) .. " min" end
    return nil
end

local function draw_notice(p, theme, text)
    local w, h = p:size()
    p:rect(0, 0, w, h, { color = faded(theme.warning, 35), rounding = 6 })
    p:icon(8, 5, warn_icon(), { size = 13, color = theme.warning })
    p:text(28, 4, fit(p, text, w - 34, { size = 12 }), { size = 12, color = theme.warning })
end

local function session_cells(theme, clock)
    local s = Bot.session
    local seconds = s.started and (clock - s.started) / 1000 or 0
    if Bot.story_on() then
        local done, total = Bot.by_id.story.progress(clock)
        return {
            { "steps", done .. "/" .. total }, { "level", tostring(core.object_manager.get_local_player() and core.object_manager.get_local_player():get_level() or "-") },
            { "loot", money(s.value, s.value_ex), theme.warning }, { "deaths", tostring(s.deaths), s.deaths > 0 and theme.error or nil },
        }, W.fmt_time(seconds)
    end
    return {
        { "maps", tostring(s.maps) },
        { "per hour", seconds > 60 and string.format("%.1f", s.maps * 3600 / seconds) or "-" },
        { "loot", money(s.value, s.value_ex), theme.warning },
        { "deaths", tostring(s.deaths), s.deaths > 0 and theme.error or nil },
    }, W.fmt_time(seconds)
end

local function caption(theme, left, right)
    panel:canvas(16, function(p)
        p:text(0, 1, left, { size = 11, font = "semibold", color = theme.muted })
        if right then p:text(p:size(), 1, right, { size = 11, font = "mono", color = theme.muted, align = "right" }) end
    end)
end

function O.rune_cells(theme, r)
    return {
        { "got so far", money(r.got_div, r.got), theme.success },
        { "still to come", "~" .. money(r.coming_div, r.coming), theme.warning },
        { "runes taken", r.taken .. " / " .. r.count },
    }, r.unpriced > 0 and r.unpriced .. " without a price" or nil
end

local function draw_runes(theme, r)
    local cells, note = O.rune_cells(theme, r)
    caption(theme, "Rune profit", note)
    panel:canvas(40, function(p) draw_numbers(p, theme, cells) end)
end

local BLOOD_FULL = 95000

function O.breach_cells(theme, b)
    local note = b.blood and short_number(b.blood) .. " Hiveblood" or nil
    if b.blood and b.blood >= BLOOD_FULL then note = "Hiveblood is nearly full" end
    return {
        { "closed", b.closed .. " / " .. b.total },
        { "stabilised", tostring(b.stable), theme.success },
        { "Hiveblood", "+" .. short_number(math.max(0, (b.blood or 0) - (b.blood_start or b.blood or 0))), theme.warning },
        { "wombgifts", tostring(b.wombgifts) },
    }, note
end

local function draw_breach(theme, b)
    local cells, note = O.breach_cells(theme, b)
    caption(theme, "Breaches", note)
    panel:canvas(40, function(p) draw_numbers(p, theme, cells) end)
end

local AT_PIT_MS = 2000

function O.abyss_cells(theme, a, clock)
    local here = a.at ~= nil and clock - a.at < AT_PIT_MS
    local note = a.boss_waits and "the boss waits" or nil
    if a.total == 0 then
        note = "none found yet"
    elseif a.given_up > 0 then
        note = a.given_up .. " did not close"
    end
    return {
        { "pits closed", a.closed .. " / " .. a.total, theme.success },
        { "monsters left", here and tostring(a.left) or "-", here and a.left > 0 and theme.error or nil },
        { "wave", here and a.wave > 0 and tostring(a.wave) or "-" },
        { "troves", tostring(a.troves), theme.warning },
    }, note
end

local function draw_abyss(theme, a, clock)
    local cells, note = O.abyss_cells(theme, a, clock)
    caption(theme, "Abysses", note)
    panel:canvas(40, function(p) draw_numbers(p, theme, cells) end)
end

local function plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
end

function O.ritual_cells(theme, r, clock)
    local note = nil
    if r.left_at and clock - r.left_at < AT_PIT_MS then
        note = plural(r.left, "enemy", "enemies") .. " in the circle"
    elseif r.total == 0 then
        note = "none found yet"
    elseif r.left_out > 0 then
        note = plural(r.left_out, "altar", "altars") .. " left out"
    elseif r.boss_waits then
        note = "the boss waits"
    end
    return {
        { "altars done", r.done .. " / " .. r.total, theme.success },
        { "tribute", r.tribute and short_number(r.tribute) or "-" },
        { "bought", r.bought > 0 and money(r.value, r.value_ex) or "-", theme.warning },
        { "deferred", tostring(r.saved or r.deferred) },
    }, note
end

local function draw_ritual(theme, r, clock)
    local cells, note = O.ritual_cells(theme, r, clock)
    caption(theme, "Rituals", note)
    panel:canvas(40, function(p) draw_numbers(p, theme, cells) end)
end

local function draw_session(theme, clock)
    local cells, time = session_cells(theme, clock)
    caption(theme, "Since the start", time)
    panel:canvas(40, function(p) draw_numbers(p, theme, cells) end)
end

local WINDOWS = { "stash", "guild_stash", "purchase", "sell", "trade", "merchant_shop", "exchange", "character", "passive_tree", "world_map" }
local COVER_MS = 100
local cover = { at = -math.huge, open = false }

function O.covered()
    local now = core.get_update_time()
    if now - cover.at < COVER_MS then return cover.open end
    cover.at, cover.open = now, false
    for _, name in ipairs(WINDOWS) do
        if core.game_ui.is_open(name) == true then
            cover.open = true
            break
        end
    end
    return cover.open
end

function O.render(theme)
    local cfg = Store.cfg().overlay
    if not cfg.enabled or O.covered() then return end
    local clock = core.get_update_time()
    if not Bot.running and not (Bot.stopped_at and clock - Bot.stopped_at < STOPPED_MS) then return end
    panel = panel or core.hud.panel({ id = "copilot_bot", title = "Map Bot", x = 24, y = 120, width = WIDTH })
    local now = steady(clock)
    panel:canvas(52, function(p) draw_head(p, theme, now) end)
    if not Bot.running then
        if #now.sub > LONG_REASON then
            panel:canvas(52, function(p)
                for i, line in ipairs(D.wrap(p, now.sub, p:size(), 3, { size = 12 })) do p:text(0, (i - 1) * 17, line, { size = 12, color = theme.text }) end
            end)
        end
        draw_session(theme, Bot.stopped_at)
        return
    end
    local full = cfg.style ~= "small"
    local text = notice()
    if text then panel:canvas(24, function(p) draw_notice(p, theme, text) end) end
    local quest = Bot.story_on() and Bot.by_id.story.brief(clock)
    if quest then
        local lines = O.story_lines(quest)
        panel:canvas(54 + #lines * 18, function(p) draw_story(p, theme, quest, lines) end)
    end
    local m = Bot.map
    if m then
        local clear = Bot.by_id.clear
        panel:canvas(38, function(p) draw_map(p, theme, m, clear and clear.explored() or 0) end)
        if m.runes and m.runes.count > 0 then draw_runes(theme, m.runes) end
        if m.breach and m.breach.total > 0 then draw_breach(theme, m.breach) end
        if m.abyss and (m.abyss.goal or m.abyss.total > 0) then draw_abyss(theme, m.abyss, clock) end
        if m.ritual then draw_ritual(theme, m.ritual, clock) end
        if full then
            update_goals(m, clock)
            local list = checklist(m)
            if #list > 0 then panel:canvas(math.min(MAX_GOALS, #list) * 19, function(p) draw_goals(p, theme, list) end) end
            panel:canvas(40, function(p)
                draw_numbers(p, theme, {
                    { "kills", tostring(m.kills) }, { "rares", tostring(m.rare_kills) }, { "items", tostring(m.loot) }, { "worth", money(m.value, m.value_ex), theme.warning },
                })
            end)
        end
    end
    if not full then return end
    local device = King.mcfg("device")
    if device.strategy == Atlas.HIDEOUT_HUNTER and device.hideout_overlay ~= false then
        panel:separator()
        HuntView.draw(panel, theme, Bot, device)
    end
    if #Bot.pickups > 0 then
        panel:separator()
        caption(theme, "Last loot")
        local at = os.time()
        panel:canvas(math.min(LOOT_ROWS, #Bot.pickups) * 26, function(p) draw_loot(p, theme, at) end)
    end
    panel:separator()
    draw_session(theme, clock)
end

return O
