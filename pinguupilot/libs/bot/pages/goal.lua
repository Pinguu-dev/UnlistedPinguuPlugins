local Bot = require("bot.init")
local Store = require("bot.store")
local Atlas = require("bot.atlas")
local Marks = require("bot.marks")
local Progression = require("bot.progression")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local Choices = require("bot.choices")
local King = require("bot.king")
local Rite = require("bot.rite")
local RiteView = require("bot.riteview")
local Scan = require("bot.ritescan")
local InMap = require("bot.pages.inmap")
local Nav = require("nav")
local D = require("draw")
local kit = require("kit")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local P = {}

local DEFAULT, MANUAL = "Default", "Manual Map Clearer"
local EXPEDITION, QUESTS = "Expedition Farmer", "Atlas Progression"

P.LOOKS = {
    [DEFAULT] = { title = "Next best map", picture = "waystone", text = "Any open map that fits your rules" },
    ["Atlas Points"] = { title = "Atlas points", picture = "points", text = "Bosses that give a passive point" },
    [QUESTS] = { title = "Atlas quests", picture = "book", text = "The quest lines, step by step" },
    [MANUAL] = { title = "I open the maps", picture = "portal", text = "You open a map, it clears it" },
    [Atlas.RITUAL_FARMER] = { title = "Ritual", picture = "ritual", text = "Maps with Ritual altars" },
    [King.NAME] = { title = King.NAME, picture = "tablet_ritual", text = "The path of your head, best bonus first" },
    [Atlas.BREACH_FARMER] = { title = "Breach", picture = "breach", text = "As many Breaches as possible" },
    [Atlas.ABYSS_FARMER] = { title = "Abyss", picture = "abyss", text = "Maps with Abysses, closes every pit" },
    [EXPEDITION] = { title = "Expedition", picture = "expedition", text = "The quest line, then logbooks" },
    ["Deliriousness Farmer"] = { title = "Delirium", picture = "delirium", text = "Maps in the fog, deepest first" },
    ["Biome Farmer"] = { title = "Biomes", picture = "biome", text = "Maps in the biomes you choose" },
    ["Citadel Rusher"] = { title = "Citadels", picture = "citadel", text = "Straight to the next Citadel" },
    ["Cleansed Farmer"] = { title = "Cleansed maps", picture = "cleansed", text = "Cleansed maps, else a Nexus" },
    ["Corrupted Nexus Rusher"] = { title = "Corrupted Nexus", picture = "corrupted", text = "Straight to the closest Nexus" },
    ["Jade Isles Rusher"] = { title = "Jade Isles", picture = "jade", text = "Finds and runs The Jade Isles" },
    [Atlas.HIDEOUT_HUNTER] = { title = "Player Hideouts", picture = "playerhideout", text = "Hideouts with a good reward" },
}

local COLUMNS = {
    { title = "Keep it simple", goals = { DEFAULT, "Atlas Points", QUESTS, MANUAL } },
    { title = "Farm one thing", goals = { Atlas.RITUAL_FARMER, King.NAME, Atlas.BREACH_FARMER, Atlas.ABYSS_FARMER, EXPEDITION, "Deliriousness Farmer" } },
    { title = "Travel to special maps", goals = { "Biome Farmer", "Citadel Rusher", "Cleansed Farmer", "Corrupted Nexus Rusher", "Jade Isles Rusher", Atlas.HIDEOUT_HUNTER } },
}
local WALKS = {
    ["Biome Farmer"] = true, ["Cleansed Farmer"] = true, [Atlas.RITUAL_FARMER] = true, [King.NAME] = true,
    [Atlas.BREACH_FARMER] = true, [Atlas.ABYSS_FARMER] = true,
}

local PICK_KINDS = { Marks.RUN, Marks.PREFER, Marks.SKIP }
local PICK_NAMES = { "Run", "Prefer", "Never" }

local TILE_H = 52
local STEP_H = 34
local STEP_TALL_H = 48
local QUESTS_MS = 1000

local PICKS_SHOWN = 6

local open_pick = nil
local all_picks = false
local peek = nil
local quest_group = 1
local quests = { at = -math.huge, rows = {}, problems = 0 }

local function option(t, key, label, values, names, detail)
    kit.field(label, function()
        local ch, i = kit.segmented(label .. "##" .. key, names, table.find(values, t[key]) or 1)
        if ch then
            t[key] = values[i]
            Store.touch()
        end
    end, { detail = detail })
end

local function needs_module(id, text)
    if Store.module(id).enabled ~= false then return end
    kit.callout("warning", text .. " is turned off, so no maps are started.")
    core.imgui.push_id("turn_on_" .. id)
    if kit.button("Turn it on", { kind = "primary" }) then
        Store.module(id).enabled = true
        Store.touch()
    end
    core.imgui.pop_id()
end

local function order_rows(dm)
    W.toggle(dm, "prefer_unattempted", "New maps first", "Before maps it failed once")
    W.toggle(dm, "prefer_points", "Maps with Atlas points first")
    Choices.pick(dm, "prefer_content", "Content it likes", "content", { placeholder = "Anything" })
end

local function biome_rows(dm)
    if (dm.biomes or "") == "" then kit.callout("warning", "Choose at least one biome.") end
    Choices.pick(dm, "biomes", "Biomes", "biome")
end

local function delirium_rows(dm)
    W.number(dm, "max_delirium", "Deliriousness up to", { min = 0, max = 500, detail = "Leaves out maps deeper in the fog" })
end

local function jade_rows(dm)
    W.toggle(dm, "jade_only_unlock", "Only uncover them", "You run them yourself")
end

local function ritual_rows()
    needs_module("ritual", "Ritual")
    kit.text("Goes to maps with altars. When none is close it runs a normal map with a Ritual tablet.", { muted = true })
end

local function king_rows()
    needs_module("ritual", "Ritual")
    local s = King.settings()
    W.toggle(s, "boss_first", "Kill the boss first", "It returns in the Rituals and gives tribute")
    kit.reveal("king_boss", s.boss_first == true, function()
        W.number(s, "boss_minutes", "Give up on the boss after", { min = 2, max = 30, unit = "min" })
    end)
    W.toggle(s, "rite_auto", "Attach the next head by itself", "Goes to Caer Tarth when the path is done, stops without heads")
    kit.reveal("king_heads", s.rite_auto ~= false, function()
        W.tabs(s, "rite_tabs", "Your heads are in", "Heads in your bag are used first", "Any stash tab")
    end)
    kit.reveal("king_only", s.rite_auto == false, function()
        W.toggle(s, "only_path", "Stop when the path is done", "Off = goes on with other Ritual maps")
    end)
end

local function breach_rows(dm)
    needs_module("breach", "Breach")
    W.toggle(dm, "breach_no_water", "Stay off the water", "Water maps only when no land map is open")
    W.toggle(dm, "breach_hives", "Also run Hives", "Defends Ailith, slower than a Breach")
end

local function abyss_rows(dm)
    needs_module("abyss", "Abyss")
    W.toggle(dm, "abyss_no_water", "Stay off the water", "Water maps only when no land map is open")
end

local function hideout_rows(dm)
    needs_module("playerhideout", "Player Hideouts")
    W.number(dm, "hideout_min_ex", "Reward worth at least", { min = 0, max = 100000, unit = "ex", detail = "0 = every hideout" })
    W.toggle(dm, "hideout_unknown", "Also without a known price", "Such as 10x Currency")
    W.toggle(dm, "hideout_towers", "Use towers on the way", "They uncover a large part of the Atlas")
    local hunt = Atlas.hunt
    if hunt then kit.kv("Seen on the Atlas", hunt.hideouts .. " hideouts, " .. hunt.marked .. " modified maps") end
end

local function expedition_rows(dm)
    if not EF then return end
    option(dm, "exp_mode", "Farm", EF.MODES, { "Logbooks", "Bosses" })
    kit.reveal("exp_policy", dm.exp_mode ~= EF.MODES[2], function()
        option(dm, "exp_subarea_policy", "Boss areas", EF.POLICIES, { "Always", "On the way", "Never" })
    end)
    W.toggle(dm, "exp_auto_quest", "Quest line first", "Until the ocean is open")
    Choices.pick(dm, "exp_sagas", "Sagas to use", "saga", { placeholder = "None" })
    kit.reveal("exp_sagas", (dm.exp_sagas or "") ~= "", function()
        W.toggle(dm, "exp_sagas_optional", "Go on without a Saga", "Off = stops when one is missing")
    end)
    Parts.more("expedition", "Fine tuning", function()
        W.toggle(dm, "exp_load_until_found", "Take the first target it finds", "Faster than loading the whole Atlas")
        W.toggle(dm, "exp_force_extend", "Extend the ocean next time", "Turns itself off again")
    end)
    if kit.running() then return end
    local ok, es = pcall(EF.status)
    if not ok or type(es) ~= "table" then return end
    if es.quest_order ~= nil then kit.kv("Quest", tostring(es.quest_text or es.quest_order) .. (es.quest_complete and "  (done)" or "")) end
    if es.stage then kit.kv("Doing now", tostring(es.stage)) end
    if es.why then kit.kv("Last choice", tostring(es.why)) end
    if es.kingsmarch then kit.kv("Kingsmarch", tostring(es.kingsmarch)) end
end

local function read_quests(p)
    local now = core.get_update_time()
    if now - quests.at < QUESTS_MS then return end
    quests.at, quests.problems, quests.names, quests.rows = now, 0, {}, {}
    for i, g in ipairs(Progression.GROUPS) do
        local done, rows, cur = 0, {}, Progression.current(g)
        for k, s in ipairs(g.states) do
            local finished = s.done()
            local on = p.states[g.name][s.name] == true
            local errs = not finished and not s.disabled and Progression.errors(s) or nil
            if finished then done += 1 end
            if errs and Progression.enabled(p, g, s) then quests.problems += 1 end
            rows[k] = {
                state = s, done = finished, on = on, next = s == cur and on and not s.disabled,
                note = finished and "Done" or s.disabled and "Do it yourself" or not on and "Skipped" or s == cur and "Next" or "Open",
                needs = errs and "Needs: " .. table.concat(errs, ", ") or s.disabled and not finished and s.reason or nil,
            }
        end
        quests.names[i] = g.name .. "  " .. done .. "/" .. #g.states
        quests.rows[i] = rows
    end
end

local function quest_steps(p, group, rows)
    local theme = core.ui.theme()
    local height = 0
    for _, r in ipairs(rows) do height += r.needs and STEP_TALL_H or STEP_H end
    local clicked = nil
    kit.canvas(nil, height, function(c)
        local w = c:size()
        local y = 0
        for _, r in ipairs(rows) do
            local h = r.needs and STEP_TALL_H or STEP_H
            local fixed = r.done or r.state.disabled
            local over, hit = false, false
            if not fixed then over, hit = c:hit(0, y, w, h - 2) end
            if hit then clicked = r.state end
            if r.next or over then c:rect(0, y, w, h - 2, { color = r.next and D.faded(theme.accent, 28) or D.faded(theme.muted, 26), rounding = 8 }) end
            local color = r.done and theme.success or r.next and theme.accent or theme.muted
            c:icon(10, y + 8, W.icon(r.done and "check" or r.next and "chevron-right" or r.state.disabled and "hand" or r.on and "circle" or "x") or "x", { size = 16, color = color })
            local note = { size = 11.5 }
            local right = c:measure(r.note, note) + 14
            c:text(36, y + 7, D.fit(c, r.state.name, w - 46 - right, { size = 13 }), { size = 13, color = (r.done or fixed or not r.on) and theme.muted or theme.text })
            c:text(w - 10, y + 8, r.note, { size = 11.5, color = color, align = "right" })
            if r.needs then c:text(36, y + 26, D.fit(c, r.needs, w - 46, { size = 11 }), { size = 11, color = r.state.disabled and theme.muted or theme.warning }) end
            y += h
        end
    end)
    if clicked then
        local states = p.states[group.name]
        states[clicked.name] = states[clicked.name] ~= true
        quests.at = -math.huge
        Store.touch()
    end
end

local function quest_rows(dm)
    local p = Progression.settings(dm)
    if kit.running() then
        for _, g in ipairs(Progression.GROUPS) do
            kit.section(g.name)
            W.toggle(p.groups, g.name, "Do this quest line")
            for _, s in ipairs(g.states) do
                if not s.disabled then W.toggle(p.states[g.name], s.name, s.name) end
            end
        end
        return
    end
    read_quests(p)
    if quests.problems > 0 then kit.callout("warning", "Some steps need another setting first. They are marked in the quest lines.") end
    kit.field("Quest line", function()
        local ch, i = kit.dropdown("quest_group", quests.names, quest_group)
        if ch then quest_group = i end
    end)
    local g = Progression.GROUPS[quest_group]
    core.imgui.push_id("prog_" .. g.name)
    W.toggle(p.groups, g.name, "Do this quest line")
    kit.reveal("steps", p.groups[g.name] == true, function()
        kit.text("Click a step to skip it.", { muted = true })
        quest_steps(p, g, quests.rows[quest_group])
    end)
    core.imgui.pop_id()
end

local ROWS = {
    [DEFAULT] = order_rows,
    ["Biome Farmer"] = biome_rows,
    ["Deliriousness Farmer"] = delirium_rows,
    ["Jade Isles Rusher"] = jade_rows,
    [EXPEDITION] = expedition_rows,
    [QUESTS] = quest_rows,
    [Atlas.RITUAL_FARMER] = ritual_rows,
    [King.NAME] = king_rows,
    [Atlas.BREACH_FARMER] = breach_rows,
    [Atlas.ABYSS_FARMER] = abyss_rows,
    [Atlas.HIDEOUT_HUNTER] = hideout_rows,
    [MANUAL] = function() kit.text("Open a map in the map device. The bot walks into your portal, clears the map and waits for the next one.", { muted = true }) end,
}
local TITLES = { [DEFAULT] = "Which map comes first?" }

local function goal_card(dm, goal)
    kit.card(TITLES[goal] or P.LOOKS[goal].title, function() ROWS[goal](dm) end)
end

local function choose(dm, goal)
    dm.strategy = goal
    peek = nil
    Store.touch()
end

local function peek_card(dm, goal)
    kit.card(P.LOOKS[goal].title, function()
        kit.callout("info", "This is not your goal right now, so these settings rest.")
        if kit.button("Make it my goal", { kind = "secondary", icon = W.icon("check") }) then choose(dm, goal) end
        kit.same_line()
        if kit.button("Close", { kind = "ghost" }) then peek = nil end
        ROWS[goal](dm)
    end)
end

local function start_rows(dm)
    local manual = dm.strategy == MANUAL
    kit.space(6)
    Parts.switches({ { t = dm, key = "enabled", label = manual and "Walk into the map I open" or "Open the next map by itself", icon = "play" } })
    if kit.running() or manual then return end
    local step, note, node = Bot.by_id.device.status()
    kit.kv("Next map", node and node.name or "Not chosen yet")
    if Bot.running then kit.kv("Doing now", tostring(step) .. (note and "  (" .. note .. ")" or "")) end
end

local function tiles_card(dm)
    kit.card("What is your goal on the Atlas?", function()
        local current = dm.strategy or DEFAULT
        kit.columns({ 1, 1, 1 }, function(col)
            local group = COLUMNS[col]
            kit.section(group.title)
            local tiles = {}
            for i, name in ipairs(group.goals) do
                local look = P.LOOKS[name]
                tiles[i] = { title = look.title, text = look.text, picture = look.picture, icon = "map", selected = name == current }
            end
            core.imgui.push_id("goals_" .. col)
            local clicked = Parts.tiles(tiles, { min = 1000, height = TILE_H })
            core.imgui.pop_id()
            if clicked then choose(dm, group.goals[clicked]) end
            if col == 1 then start_rows(dm) end
        end)
    end)
end

local function allowed_card(dm, goal)
    local walks = kit.running() or WALKS[goal] == true
    kit.card("Which maps are allowed?", function()
        kit.reveal("walks", walks, function()
            W.number(dm, "cost_limit", "Walk at most", { min = 1, max = 20, unit = "maps", detail = "To reach a map that fits the goal" })
            W.toggle(dm, "skip_attempted", "Skip maps it already tried")
        end)
        W.toggle(dm, "allow_unique", "Run unique maps")
        W.toggle(dm, "allow_citadels", "Run Citadels")
        W.toggle(dm, "avoid_corrupted", "Skip corrupted maps")
        Choices.pick(dm, "map_filter", "Maps it never runs", "map", { placeholder = "None", color = core.ui.theme().error })
        Parts.more("allowed", "Fine tuning", function()
            if goal ~= DEFAULT then
                kit.section("When no map fits the goal")
                order_rows(dm)
                kit.section("More")
            end
            W.number(dm, "attempted_cost", "Tried maps count as", { min = 1, max = 10, step = 0.1, decimals = 2, unit = "maps", detail = "Higher = rather takes a detour" })
            W.toggle(dm, "sacred_bloom", "Use Sacred Bloom", "On maps with wisps, once per map")
            W.number(dm, "atlas_load_limit_s", "Look at the Atlas for", { min = 5, max = 120, unit = "s" })
            W.number(dm, "atlas_node_limit", "Look at up to", { min = 100, max = 20000, unit = "maps", detail = "The closest first" })
        end)
    end)
end

local function pick_rows(list, count)
    local theme = core.ui.theme()
    local rows, place = {}, 0
    for i = 1, count do
        local m = list[i]
        local kind = table.find(PICK_KINDS, m.kind) or 1
        local run = m.kind == Marks.RUN
        if run then place += 1 end
        local key = Marks.key(m.x, m.y)
        rows[i] = {
            key = key, title = tostring(m.name), detail = Marks.notes[key],
            badge = run and "Run " .. place or PICK_NAMES[kind], badge_color = run and theme.accent or m.kind == Marks.PREFER and theme.warning or theme.error,
        }
    end
    return rows
end

local function pick_list()
    local list = Marks.list()
    if #list == 0 then
        kit.text("None yet. Stop the bot, open the Atlas, press \"Pick maps\" and click the maps you want.", { muted = true })
        return
    end
    local count = all_picks and #list or math.min(#list, PICKS_SHOWN)
    local event = kit.sortable("picks", pick_rows(list, count), { removable = true, drag = true, open = open_pick, body = function(i)
        local m = list[i]
        local ch, k = kit.segmented("pick_kind", PICK_NAMES, table.find(PICK_KINDS, m.kind) or 1)
        if ch then
            m.kind = PICK_KINDS[k]
            m.tries = nil
            Marks.save()
        end
    end })
    if event then
        if event.kind == "move" then
            Marks.move(event.from, event.to)
        elseif event.kind == "remove" then
            Marks.remove(event.index)
        elseif event.kind == "open" then
            open_pick = open_pick ~= event.key and event.key or nil
        end
    end
    if #list > PICKS_SHOWN then
        if kit.button(all_picks and "Show less" or "Show all " .. #list, { kind = "ghost", icon = W.icon(all_picks and "chevron-up" or "chevron-down") }) then all_picks = not all_picks end
        kit.same_line()
    end
    if kit.button("Remove all", { kind = "ghost", icon = W.icon("trash-2") }) then Marks.clear() end
end

local function picks_card(dm)
    kit.card("Maps you picked yourself", function()
        W.toggle(dm, "use_marks", "Use my picked maps", "They come before the goal")
        kit.reveal("picked_maps", dm.use_marks ~= false, function()
            W.number(dm, "mark_range", "Take preferred maps within", { min = 1, max = 20, unit = "maps" })
            pick_list()
        end)
    end)
end

local function bonus_rows()
    local s = King.settings()
    for i = 1, 2 do W.toggle(s, Rite.WANTED[i].key, Rite.WANTED[i].label) end
    Parts.more("rite", "More bonuses", function()
        for i = 3, #Rite.WANTED do W.toggle(s, Rite.WANTED[i].key, Rite.WANTED[i].label) end
        W.toggle(s, "rite_any", "One of them is enough", "Off = the path must have all of them")
        kit.reveal("rite_auto_more", s.rite_auto ~= false, function()
            W.toggle(s, "rite_best", "Take the best one it can find", "When no path has all of them")
        end)
        W.toggle(s, "rite_review", "Ask me before taking it", "Only when you start the search with the button")
    end)
end

local function value_rows()
    local s = King.settings()
    W.number(s, "rite_min_value", "Path must be worth at least", { min = 0, max = 500, step = 0.5, decimals = 1, unit = "Divine" })
    W.number(s, "rite_map_worth", "One Ritual map is worth", { min = 0, max = 50, step = 0.1, decimals = 1, unit = "Divine", detail = "Sets what bonuses like more Tribute count for. 0 = only loot counts" })
    kit.reveal("rite_low_rows", s.rite_auto ~= false, function()
        W.choice(s, "rite_low", "When no path is worth that", { King.LOW_MAPS, King.LOW_BEST, King.LOW_STOP }, "The head is only used when a path is taken")
        kit.reveal("rite_low_count", s.rite_low == King.LOW_MAPS, function() W.number(s, "rite_low_maps", "Look again after", { min = 1, max = 50, unit = "maps" }) end)
    end)
    W.number(s, "rite_scan_tries", "Look at up to", { min = 5, max = 400, unit = "paths" })
end

local function choice_rows()
    local s = King.settings()
    W.segmented(s, "rite_choice", "Choose the path by", { King.VALUE, King.FIXED })
    if King.by_value() then value_rows() else bonus_rows() end
end

local sure = nil

local function confirmed(id, text)
    if sure ~= id then return false end
    kit.callout("warning", text)
    local yes = kit.button("Yes, use the head", { kind = "danger" })
    kit.same_line()
    if kit.button("Cancel", { kind = "ghost" }) or yes then sure = nil end
    return yes
end

local SCAN_SHOWN = 8
local all_paths = false

local function scan_rows()
    local theme = core.ui.theme()
    local free = not (Scan.active or Rite.active or Bot.running)
    Scan.revalue()
    for i, r in ipairs(Scan.results) do
        if i > SCAN_SHOWN and not all_paths then break end
        local maps = {}
        for k, m in ipairs(Scan.route(r)) do maps[k] = tostring(m.name) end
        kit.item("rite_scan_" .. i, string.format("%d. about %.2f Divine", i, r.value), { icon = W.icon("gem"), detail = table.concat(maps, " > "), dot = i == 1 and theme.success or nil })
        local lines = {}
        for _, kid in ipairs(r.parts) do
            for _, l in ipairs(kid.lines) do lines[#lines + 1] = l.text .. (l.unknown and " (no price)" or string.format(" (%.2f)", l.value)) end
        end
        kit.text(table.concat(lines, ", "), { muted = true })
        if kit.button("Show path " .. i .. " on the Atlas", { kind = "ghost", icon = W.icon("map") }) then
            Rite.route = Scan.route(r)
            RiteView.show()
        end
        if free and sure ~= r then
            kit.same_line()
            if kit.button("Take path " .. i, { kind = "ghost", icon = W.icon("check") }) then sure = r end
        end
        if free and confirmed(r, "This takes path " .. i .. " and uses up your Head of the King.") then Rite.take(r) end
    end
    if #Scan.results > SCAN_SHOWN and kit.button(all_paths and "Show less" or "Show all " .. #Scan.results, { kind = "ghost", icon = W.icon(all_paths and "chevron-up" or "chevron-down") }) then all_paths = not all_paths end
end

local function scan_card()
    if kit.running() then return end
    kit.card("Compare paths without using the head", function()
        kit.text("Stand next to the statue in Caer Tarth with a Head of the King. This opens the map selection again and again, reads every bonus and lists the best paths. It never picks the last map, so the head stays in your bag.", { muted = true })
        if not King.by_value() then
            local s = King.settings()
            W.number(s, "rite_scan_tries", "Look at up to", { min = 5, max = 400, unit = "paths" })
            W.number(s, "rite_map_worth", "One Ritual map is worth", { min = 0, max = 50, step = 0.1, decimals = 1, unit = "Divine", detail = "Sets what bonuses like more Tribute count for. 0 = only loot counts" })
        end
        if Scan.active then
            if kit.button("Stop comparing", { kind = "danger" }) then Scan.cancel() end
        elseif Bot.running then
            kit.text("Stop the bot to compare paths.", { muted = true })
        elseif not Rite.active and kit.button("List the best paths (head is kept)", { kind = "primary", icon = W.icon("list") }) then
            Scan.start()
        end
        if Scan.note then kit.kv("Status", Scan.note) end
        scan_rows()
    end)
end

local function find_path()
    local auto = King.settings().rite_auto ~= false
    local value = King.by_value()
    if value then
        kit.text(auto and "No path yet. Start the bot, it takes a Head of the King to Caer Tarth, compares the paths and takes the most valuable one."
            or "No path yet. Compare the paths with the card above and take the one you like.", { muted = true })
    else
        kit.text(auto and "No path yet. Start the bot, it takes a Head of the King to Caer Tarth and attaches it until the path has:"
            or "No path yet. Stand next to the statue in Caer Tarth with a Head of the King in your bag. The bot attaches it again and again until the path has:", { muted = true })
    end
    choice_rows()
    if Rite.active then
        if kit.button("Stop the search", { kind = "danger" }) then Rite.stop("Stopped") end
    elseif Bot.running then
        if not auto then kit.text("Stop the bot to search for a path.", { muted = true }) end
    elseif confirmed("search", "This takes the first path that fits and uses up your Head of the King.") then
        Rite.start()
    elseif not value and sure ~= "search" and not Scan.active and kit.button("Find a path and use the head", { kind = "secondary", icon = W.icon("search") }) then
        sure = "search"
    end
    if Rite.note then kit.kv("Status", Rite.note) end
end

local function path_list(now)
    local theme = core.ui.theme()
    for i, r in ipairs(RiteView.rows(now)) do
        local state = r.pin.state
        local color = state == "Done" and theme.success or state == "Failed" and theme.error or nil
        kit.item("king_path_" .. i, i .. ". " .. (r.pin.name or "Map"), { icon = W.icon(state == "Done" and "check" or "map"), detail = state, dot = color })
        if state ~= "Done" and r.bonus ~= "" then kit.text(r.bonus, { muted = true }) end
    end
    if kit.button("Show it on the Atlas", { kind = "secondary", icon = W.icon("map") }) then RiteView.show() end
    if RiteView.note then kit.text(RiteView.note, { muted = true }) end
    if King.settings().rite_auto ~= false then Parts.more("rite_next", "How the next path is chosen", choice_rows) end
end

local function path_card()
    kit.card("Your path", function()
        local now = core.get_update_time()
        if kit.running() or #King.line(now) == 0 then return find_path() end
        path_list(now)
    end)
end

local function filled(list)
    local n = 0
    for _, t in ipairs(list or {}) do
        if t.enabled then n += 1 end
    end
    return n
end

local function counted(on, own, count, kind)
    if on == false then return "No " .. kind .. " tablets", false end
    if own == true then return "Your own choice for " .. kind, true end
    return "Up to " .. count .. " " .. kind .. " tablets in each map", true
end

local function tablets_state(dm, goal)
    if goal == Atlas.BREACH_FARMER then return counted(dm.breach_tablets, dm.breach_tablet_own, dm.breach_tablet_count, "Breach") end
    if goal == Atlas.ABYSS_FARMER then return counted(dm.abyss_tablets, dm.abyss_tablet_own, dm.abyss_tablet_count, "Abyss") end
    if goal == King.NAME and King.settings().tablet_own == true then return "Your own choice for " .. King.NAME, true end
    if goal == Atlas.RITUAL_FARMER and dm.ritual_tablets ~= false and dm.ritual_tablet_own == true then return "Your own choice for Ritual", true end
    if goal == King.NAME then return King.settings().tablet_must and "Ritual tablets, never a map without one" or "Ritual tablets as long as you have some", true end
    if goal == Atlas.RITUAL_FARMER and dm.ritual_tablets ~= false then return "Ritual tablets when no Ritual map is close", true end
    if goal == EXPEDITION and (dm.exp_way_own or dm.exp_grand_own) then return "Own tablets for Expedition", true end
    local n = filled(dm.tablets)
    if n == 0 then return "No tablets are used", false end
    return n .. (n == 1 and " slot is filled" or " slots are filled"), true
end

local function waystones_state(dm, goal)
    if goal == King.NAME then
        local s = King.settings()
        return "Tier " .. tostring(s.tiers) .. (s.corrupt and ", corrupted" or "")
    end
    local first, n = nil, 0
    for _, sp in ipairs(dm.specs or {}) do
        if sp.enabled ~= false then
            first = first or sp
            n += 1
        end
    end
    if not first then return "None is chosen, so no map can start", true end
    return "First \"" .. tostring(first.name) .. "\", tier " .. tostring(first.tiers) .. (n > 1 and ", then " .. n - 1 .. " more" or "")
end

local function inmap_state()
    local look = InMap.LOOKS[Store.cfg().strategy]
    local minutes = Bot.time_limit()
    return (look and look.title or "Own style") .. (minutes > 0 and ", at most " .. minutes .. " minutes" or ", no time limit")
end

local function also_card(dm, goal)
    if kit.running() then return end
    kit.card("Also set this up", function()
        local warning = core.ui.theme().warning
        if goal ~= MANUAL then
            local waystones, missing = waystones_state(dm, goal)
            Parts.link("Waystones", waystones, "waystones", nil, { color = missing and warning or nil })
            local tablets, used = tablets_state(dm, goal)
            Parts.link("Tablets", tablets, "tablets")
            if used and (dm.tablet_tabs or "") == "" then
                Parts.link("Stash tab for tablets", "None yet, only your inventory is used", "stash", nil, { color = warning })
            end
        end
        Parts.link("In the map", inmap_state(), "inmap")
        if goal == Atlas.RITUAL_FARMER or goal == King.NAME then
            Parts.link("Ritual shop", "What your tribute is spent on", "ritualshop")
        elseif goal == EXPEDITION then
            local tabs = dm.exp_logbook_tabs or ""
            local none = dm.exp_logbook_any ~= true and tabs == ""
            Parts.link("Stash tab for logbooks", dm.exp_logbook_any and "Any stash tab" or none and "None yet" or tabs, "stash", nil, { color = none and warning or nil })
        end
    end)
end

local function draw_story()
    kit.card("Story mode is on", function()
        Parts.intro("book", "book-open", "The bot plays the campaign now and runs no maps, so no goal is needed. Your goal is kept for later.")
        kit.grid(2, function(i)
            if i == 1 then
                Parts.link("Story", "Everything about the campaign", "story")
            else
                Parts.link("Play maps instead", "Choose another play style", "inmap")
            end
        end, { min = 320 })
    end)
end

function P.areas()
    local out = { {
        name = "Maps",
        draw = function()
            local dm = Store.module("device")
            tiles_card(dm)
            allowed_card(dm, DEFAULT)
            picks_card(dm)
        end,
    } }
    for _, name in ipairs(Atlas.STRATEGIES) do
        if name ~= MANUAL and ROWS[name] then
            out[#out + 1] = {
                name = P.LOOKS[name].title, part = name,
                draw = function()
                    goal_card(Store.module("device"), name)
                    if name == King.NAME then
                        scan_card()
                        path_card()
                    end
                end,
            }
        end
    end
    return out
end

function P.draw()
    local dm = Store.module("device")
    peek = Nav.part("goal") or peek
    if Bot.story_on() and not peek then return draw_story() end
    tiles_card(dm)
    local goal = dm.strategy or DEFAULT
    if peek == goal then peek = nil end
    local own = ROWS[goal] ~= nil
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            if peek then peek_card(dm, peek) end
            if own then goal_card(dm, goal) end
            if goal == King.NAME or peek == King.NAME then
                scan_card()
                path_card()
            end
            if goal ~= MANUAL and goal ~= QUESTS then picks_card(dm) end
        else
            if goal ~= MANUAL then allowed_card(dm, goal) end
            also_card(dm, goal)
            if goal == QUESTS then picks_card(dm) end
        end
    end)
end

return P
