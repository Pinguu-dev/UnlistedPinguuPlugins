local Bot = require("bot.init")
local Store = require("bot.store")
local Atlas = require("bot.atlas")
local Shop = require("bot.favourshop")
local Marks = require("bot.marks")
local Progression = require("bot.progression")
local Ways = require("bot.waystones")
local W = require("bot.widgets")
local Parts = require("bot.parts")
local Choices = require("bot.choices")
local RowList = require("rowlist")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local M = {}

local kit = require("kit")

local VIEWS = { "Where to go", "Waystones", "Tablets", "Ritual shop" }
local GOALS = {
    ["Default"] = { title = "Next best map", picture = "waystone", text = "Takes the next open map that fits your wishes." },
    ["Biome Farmer"] = { title = "Biomes", picture = "biome", text = "Runs maps in the biomes you choose." },
    ["Citadel Rusher"] = { title = "Citadels", picture = "citadel", text = "Walks to Citadels." },
    ["Cleansed Farmer"] = { title = "Cleansed maps", picture = "cleansed", text = "Runs cleansed maps, else heads for a Corrupted Nexus." },
    ["Corrupted Nexus Rusher"] = { title = "Corrupted Nexus", picture = "corrupted", text = "Walks to the closest Corrupted Nexus." },
    ["Deliriousness Farmer"] = { title = "Delirium", picture = "delirium", text = "Runs maps in the fog, the deepest first." },
    ["Atlas Points"] = { title = "Atlas points", picture = "points", text = "Runs maps whose boss gives an Atlas passive point." },
    ["Atlas Progression"] = { title = "Atlas quests", picture = "book", text = "Works through the Atlas quest lines step by step." },
    ["Jade Isles Rusher"] = { title = "Jade Isles", picture = "jade", text = "Uncovers and runs The Jade Isles." },
    ["Expedition Farmer"] = { title = "Expedition", picture = "expedition", text = "Does the quest line, then farms logbooks." },
    ["Ritual Farmer"] = { title = "Ritual", picture = "ritual", text = "Walks to maps with Ritual altars." },
    ["Breach Farmer"] = { title = "Breach", picture = "breach", text = "Opens as many Breaches as it can, with Breach tablets on every map." },
    ["Abyss Farmer"] = { title = "Abyss", picture = "abyss", text = "Walks to maps with Abysses and closes every pit." },
    ["Hideout Hunter"] = { title = "Player Hideouts", picture = "playerhideout", text = "Walks to Player Hideouts and earns their reward." },
    ["Manual Map Clearer"] = { title = "I open the maps", picture = "portal", text = "Never starts a map, only clears the one you open." },
}
local WALK_LIMIT = { ["Biome Farmer"] = true, ["Cleansed Farmer"] = true, [Atlas.RITUAL_FARMER] = true, [Atlas.BREACH_FARMER] = true, [Atlas.ABYSS_FARMER] = true }
local RETRY_COST = { ["Jade Isles Rusher"] = true, ["Atlas Progression"] = true, ["Expedition Farmer"] = true }
local TABLET_TYPES = { "Any", "Breach", "Ritual", "Delirium", "Expedition", "Abyss", "Overseer", "Irradiated", "Temple" }
local TABLET_PICTURES = {
    breach = "tablet_breach", ritual = "tablet_ritual", delirium = "tablet_delirium", expedition = "tablet_expedition",
    abyss = "tablet_abyss", overseer = "tablet_boss", temple = "tablet_temple",
}

local FIRST = {
    { "highest", "Highest tier" }, { "lowest", "Lowest tier" }, { "item_rarity", "Most item rarity" }, { "pack_size", "Most pack size" },
    { "monster_rarity", "Most monster rarity" }, { "monster_effectiveness", "Most monster effectiveness" }, { "waystone_drop_chance", "Most waystone drop chance" },
}
local VALUES = {
    { "min_item_rarity", "Item rarity", 300, "at least %d%% item rarity" }, { "min_pack_size", "Pack size", 300, "at least %d%% pack size" },
    { "min_monster_rarity", "Monster rarity", 300, "at least %d%% monster rarity" }, { "min_waystone_drop", "Waystone drop chance", 1000, "at least %d%% waystone drop chance" },
    { "min_monster_effectiveness", "Monster effectiveness", 300, "at least %d%% monster effectiveness" },
}
local MAX_TIER = 16

local view, quest_group = 1, nil
local open_spec, open_tablet = nil, nil
local tablet_set = 1
local TABLET_SETS = {
    { title = "Normal", list = "tablets" },
    { title = "On the way", list = "exp_way_tablets", own = "exp_way_own", text = "Maps you run to get to a Grand Expedition" },
    { title = "Grand Expedition", list = "exp_grand_tablets", own = "exp_grand_own", text = "Logbook areas and maps with a Grand Expedition" },
}
local spec_keys, next_key = setmetatable({}, { __mode = "k" }), 0

local function needs_module(id, text)
    if Store.module(id).enabled ~= false then return end
    kit.callout("warning", text .. " is turned off, so this goal does not start maps.")
    if kit.button("Turn it on", { kind = "primary" }) then
        Store.module(id).enabled = true
        Store.touch()
    end
end

local function hideout_goal(dm)
    needs_module("playerhideout", "Player Hideouts")
    W.number(dm, "hideout_min_ex", "Reward worth at least", { min = 0, max = 100000, unit = "ex", detail = "0 = every hideout" })
    W.toggle(dm, "hideout_unknown", "Also without a known price", "Rewards like 10x Currency have no market price")
    W.toggle(dm, "hideout_towers", "Use towers to uncover the Atlas", "A Precursor Tower uncovers a large area")
    W.toggle(dm, "hideout_overlay", "Show the route in the overlay")
    kit.reveal("hideout_flip", dm.hideout_overlay == true, function()
        W.toggle(dm, "hideout_flip", "Flip its map", "When it is upside down compared to the Atlas")
    end)
    local hunt = Atlas.hunt
    if hunt then kit.kv("Seen on the Atlas", hunt.hideouts .. " Player Hideouts, " .. hunt.marked .. " modified maps") end
end

local function ritual_goal(dm)
    needs_module("ritual", "Ritual")
    W.toggle(dm, "ritual_tablets", "Use Ritual tablets", "On normal maps, when no Ritual map is close")
    kit.reveal("ritual_tablets", dm.ritual_tablets == true, function()
        W.toggle(dm, "ritual_tablet_natural", "Also on Ritual maps")
        W.toggle(dm, "ritual_tablet_roll", "Improve them first", "Uses crafting currency")
    end)
    Shop.link(Store.module("ritual"))
end

local function breach_goal(dm)
    needs_module("breach", "Breach")
    W.toggle(dm, "breach_tablets", "Use Breach tablets", "Each one adds a Breach to the map")
    kit.reveal("breach_tablets", dm.breach_tablets == true, function()
        W.number(dm, "breach_tablet_count", "At most", { min = 1, max = 4, unit = "tablets", detail = "How many fit depends on the mods of the waystone" })
        W.choice(dm, "breach_tablet_for", "Best for", Bot.by_id.device.BREACH_GAINS, "Takes tablets with these mods first, then any Breach tablet")
        W.toggle(dm, "breach_tablet_must", "Never without a tablet", "Off = runs maps without one when they are used up")
        W.toggle(dm, "breach_tablet_roll", "Improve them first", "Uses crafting currency")
        if (dm.tablet_tabs or "") == "" then kit.callout("info", "Choose the stash tab with your tablets under Tablets. Without it only those in your inventory are used.") end
    end)
    W.number(dm, "breach_minutes", "Time for a map", { min = 5, max = 60, unit = "min", detail = "Counts when it is longer than your normal time limit" })
    W.toggle(dm, "breach_no_water", "Stay off the water", "Normal maps in Water and Ocean biomes only when no land map is open")
    W.toggle(dm, "breach_hives", "Also run Hives", "Defends Ailith, slower than a normal Breach")
    kit.reveal("breach_hives", dm.breach_hives == true and dm.breach_tablets == true, function()
        W.toggle(dm, "breach_tablet_hive", "Breach tablets there too")
    end)
end

local function abyss_goal(dm)
    needs_module("abyss", "Abyss")
    local am = Store.module("abyss")
    W.toggle(dm, "abyss_tablets", "Use Abyss tablets", "Each one adds an Abyss to the map")
    kit.reveal("abyss_tablets", dm.abyss_tablets == true, function()
        W.number(dm, "abyss_tablet_count", "At most", { min = 1, max = 4, unit = "tablets", detail = "How many fit depends on the mods of the waystone" })
        W.choice(dm, "abyss_tablet_for", "Best for", Bot.by_id.device.ABYSS_GAINS, "Takes tablets with these mods first, then any Abyss tablet")
        W.toggle(dm, "abyss_tablet_must", "Never without a tablet", "Off = runs maps without one when they are used up")
        W.toggle(dm, "abyss_tablet_roll", "Improve them first", "Uses crafting currency")
        if (dm.tablet_tabs or "") == "" then kit.callout("info", "Choose the stash tab with your tablets under Tablets. Without it only those in your inventory are used.") end
    end)
    W.number(dm, "abyss_minutes", "Time for a map", { min = 5, max = 60, unit = "min", detail = "Counts when it is longer than your normal time limit" })
    W.toggle(dm, "abyss_no_water", "Stay off the water", "Normal maps in Water and Ocean biomes only when no land map is open")
    W.toggle(am, "enter_depths", "Go into the Abyssal Depths", "Harder, with extra chests at the end")
end

local function expedition_goal(dm)
    if not EF then return end
    W.choice(dm, "exp_mode", "Farm", EF.MODES)
    kit.reveal("exp_policy", dm.exp_mode ~= EF.MODES[2], function()
        W.choice(dm, "exp_subarea_policy", "Boss areas", EF.POLICIES, "Run them as a goal, only when they are in the way, or never")
    end)
    W.toggle(dm, "exp_auto_quest", "Quest line first", "Until the ocean is open")
    kit.text("Tablets for the way and for the Grand Expedition: see Tablets above.", { muted = true })
    W.toggle(dm, "exp_use_time_limit", "Limit the time in Expedition areas")
    kit.reveal("exp_time", dm.exp_use_time_limit == true, function()
        W.number(dm, "exp_time_limit", "At the latest after", { min = 1, max = 60, unit = "min" })
    end)
    W.toggle(dm, "exp_logbook_any", "Logbooks from any stash tab")
    kit.reveal("exp_logbooks", dm.exp_logbook_any ~= true, function()
        W.tabs(dm, "exp_logbook_tabs", "Logbook tabs")
    end)
    Parts.more("expedition", "Sagas and more", function()
        Choices.pick(dm, "exp_sagas", "Sagas to use", "saga", { placeholder = "None" })
        kit.reveal("exp_sagas", (dm.exp_sagas or "") ~= "", function()
            W.toggle(dm, "exp_saga_any", "Sagas from any stash tab")
            kit.reveal("exp_saga_tabs", dm.exp_saga_any ~= true, function() W.tabs(dm, "exp_saga_tabs", "Saga tabs") end)
            W.toggle(dm, "exp_sagas_optional", "Go on without a Saga", "Off = the bot stops when one is missing")
        end)
        W.toggle(dm, "exp_load_until_found", "Stop looking at the first target", "Faster than loading the whole Atlas")
        W.toggle(dm, "exp_force_extend", "Extend the ocean next time", "Turns itself off again")
    end)
    local ok, es = pcall(EF.status)
    if ok and type(es) == "table" then
        kit.kv("Stage", tostring(es.stage or "-"))
        kit.kv("Quest", es.quest_order ~= nil and (tostring(es.quest_text or es.quest_order) .. (es.quest_complete and "  (done)" or "")) or "not started")
        if es.why then kit.kv("Last choice", tostring(es.why)) end
        if es.kingsmarch then kit.kv("Kingsmarch", tostring(es.kingsmarch)) end
    end
end

local function quest_goal(dm)
    local p = Progression.settings(dm)
    local names, problems = {}, 0
    for i, g in ipairs(Progression.GROUPS) do
        for _, s in ipairs(g.states) do
            if Progression.enabled(p, g, s) and not s.disabled and not s.done() and Progression.errors(s) then problems += 1 end
        end
        names[i] = g.name
    end
    if problems > 0 then kit.callout("warning", "Some steps need other settings before they can finish. They are marked below.") end
    quest_group = quest_group or 1
    kit.field("Quest line", function()
        local ch, i = kit.dropdown("quest_group", names, quest_group)
        if ch then quest_group = i end
    end)
    local g = Progression.GROUPS[quest_group]
    if not g then return end
    core.imgui.push_id("prog_" .. g.name)
    W.toggle(p.groups, g.name, "Do this quest line")
    local cur = Progression.current(g)
    for _, s in ipairs(g.states) do
        if s.disabled then
            kit.kv(s.name, s.done() and "done" or "not supported" .. (s.reason and ": " .. s.reason or ""))
        else
            local errs = Progression.errors(s)
            local text = s.done() and "done" or p.states[g.name][s.name] ~= true and "skipped" or s == cur and "next" or "open"
            if errs and not s.done() then text = text .. ", needs: " .. table.concat(errs, "; ") end
            W.toggle(p.states[g.name], s.name, s.name, text)
        end
    end
    core.imgui.pop_id()
end

local GOAL_SETTINGS = {
    ["Biome Farmer"] = function(dm) Choices.pick(dm, "biomes", "Biomes", "biome") end,
    ["Deliriousness Farmer"] = function(dm) W.number(dm, "max_delirium", "Deliriousness up to", { min = 0, max = 500 }) end,
    ["Jade Isles Rusher"] = function(dm) W.toggle(dm, "jade_only_unlock", "Only uncover them", "Does not run them") end,
    ["Expedition Farmer"] = expedition_goal,
    ["Atlas Progression"] = quest_goal,
    ["Manual Map Clearer"] = function(dm) W.toggle(dm, "manual_exit", "Leave when the map is done", "Off = waits until you leave yourself") end,
    [Atlas.RITUAL_FARMER] = ritual_goal,
    [Atlas.BREACH_FARMER] = breach_goal,
    [Atlas.ABYSS_FARMER] = abyss_goal,
    [Atlas.HIDEOUT_HUNTER] = hideout_goal,
}

local function goal_settings(dm, look, strategy)
    local own, walk, retry = GOAL_SETTINGS[strategy], WALK_LIMIT[strategy], RETRY_COST[strategy]
    kit.card(look.title .. " settings", function()
        if not own and not walk and not retry then kit.text("This goal needs no settings.", { muted = true }) end
        if own then own(dm) end
        if walk then
            W.number(dm, "cost_limit", "Walk at most", { min = 1, max = 20, unit = "maps" })
            W.toggle(dm, "skip_attempted", "Skip maps it already tried")
        end
        if retry then
            W.number(dm, "attempted_cost", "Tried maps count as", { min = 1, max = 10, step = 0.1, decimals = 2, unit = "maps", detail = "Higher = it rather takes a detour" })
        end
    end)
end

local PICK_KINDS = { Marks.RUN, Marks.PREFER, Marks.SKIP }
local PICK_NAMES = { "Run", "Prefer", "Never" }
local open_pick = nil

local function pick_rows()
    local theme = core.ui.theme()
    local rows, place = {}, 0
    for i, m in ipairs(Marks.list()) do
        local kind = table.find(PICK_KINDS, m.kind) or 1
        local run = m.kind == Marks.RUN
        if run then place += 1 end
        rows[i] = {
            key = Marks.key(m.x, m.y), title = tostring(m.name), detail = Marks.notes[Marks.key(m.x, m.y)],
            badge = run and "Run " .. place or PICK_NAMES[kind], badge_color = run and theme.accent or m.kind == Marks.PREFER and theme.warning or theme.error,
        }
    end
    return rows
end

local function draw_picks(dm)
    kit.card("Maps you picked", function()
        W.toggle(dm, "use_marks", "Use my picked maps", "They come before the goal")
        kit.reveal("picked_maps", dm.use_marks ~= false, function()
            W.number(dm, "mark_range", "Take preferred maps within", { min = 1, max = 20, unit = "maps" })
            local list = Marks.list()
            if #list == 0 then
                kit.text("Stop the bot, open the Atlas and press \"Pick maps\" there. Then click the maps.", { muted = true })
                return
            end
            local event = kit.sortable("picks", pick_rows(), { removable = true, drag = true, open = open_pick, body = function(i)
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
            if kit.button("Remove all", { kind = "ghost", icon = "trash-2" }) then Marks.clear() end
        end)
    end)
end

local function goal_card(dm)
    kit.card("What is your goal on the Atlas?", function()
        local tiles, current = {}, dm.strategy or "Default"
        for i, name in ipairs(Atlas.STRATEGIES) do
            local look = GOALS[name] or { title = name, text = Atlas.TEXT[name] or "" }
            tiles[i] = { title = look.title, text = look.text, picture = look.picture, icon = "map", selected = name == current }
        end
        local clicked = Parts.tiles(tiles, { min = 230 })
        if clicked then
            dm.strategy = Atlas.STRATEGIES[clicked]
            Store.touch()
        end
    end)
end

local function opening_card(dm)
    kit.card("Opening maps", function()
        W.toggle(dm, "enabled", "Open the next map by itself")
        W.toggle(dm, "prefer_unattempted", "New maps first")
        W.toggle(dm, "prefer_points", "Maps with Atlas points first")
        W.toggle(dm, "avoid_corrupted", "Skip corrupted maps")
        W.toggle(dm, "allow_unique", "Unique maps are fine")
        W.toggle(dm, "allow_citadels", "Citadels are fine")
        Parts.more("maps", "More options", function()
            Choices.pick(dm, "prefer_content", "Content it likes", "content", { placeholder = "Anything" })
            Choices.pick(dm, "map_filter", "Maps it never runs", "map", { placeholder = "None", color = core.ui.theme().error })
            W.toggle(dm, "sacred_bloom", "Use Sacred Bloom", "On maps with wisps, once per map")
            W.number(dm, "atlas_load_limit_s", "Look at the Atlas for", { min = 5, max = 120, unit = "s" })
            W.number(dm, "atlas_node_limit", "Look at up to", { min = 100, max = 20000, unit = "maps", detail = "The closest first" })
        end)
        local device = Bot.by_id.device
        if device then
            local step, note, node = device.status()
            kit.separator()
            kit.kv("Next map", node and node.name or "-")
            kit.kv("Doing now", tostring(step) .. (note and "  (" .. note .. ")" or ""))
        end
    end)
end

local function draw_goals(dm)
    goal_card(dm)
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            goal_settings(dm, GOALS[dm.strategy or "Default"] or { title = tostring(dm.strategy) }, dm.strategy)
            draw_picks(dm)
            return
        end
        opening_card(dm)
    end)
end

local function spec_key(sp)
    if not spec_keys[sp] then
        next_key += 1
        spec_keys[sp] = "spec" .. next_key
    end
    return spec_keys[sp]
end

local function spec_text(sp)
    local parts = { "Tier " .. tostring(sp.tiers), "make it " .. tostring(sp.rarity) }
    if sp.exalt then parts[#parts + 1] = "exalt" end
    if sp.vaal then parts[#parts + 1] = "corrupt" end
    if sp.omen_rolling then parts[#parts + 1] = "reroll bad mods" end
    for _, v in ipairs(VALUES) do
        if (sp[v[1]] or 0) > 0 then parts[#parts + 1] = v[4]:format(sp[v[1]]) end
    end
    local with, without = Choices.describe("waystone", sp.required), Choices.describe("waystone", sp.blacklist)
    if with then parts[#parts + 1] = "with " .. with end
    if without then parts[#parts + 1] = "without " .. without end
    return table.concat(parts, ",  ")
end

local function tier_fields(sp)
    local from, to = tostring(sp.tiers or ""):match("^%s*(%d+)%s*%-%s*(%d+)%s*$")
    if not from then
        W.text(sp, "tiers", "Tiers", "e.g. 5-16 or 1,2,3")
        return
    end
    from, to = tonumber(from), tonumber(to)
    local function save(a, b)
        sp.tiers = a .. "-" .. b
        Store.touch()
    end
    kit.field("From tier", function()
        local ch, v = kit.number("tier_from", from, { min = 1, max = MAX_TIER })
        if ch then save(v, math.max(v, to)) end
    end)
    kit.field("To tier", function()
        local ch, v = kit.number("tier_to", to, { min = 1, max = MAX_TIER })
        if ch then save(math.min(from, v), v) end
    end)
end

local function first_field(sp)
    kit.field("Take first", function()
        local names, index = {}, 1
        for i, f in ipairs(FIRST) do
            names[i] = f[2]
            if f[1] == sp.prefer then index = i end
        end
        local ch, i = kit.dropdown("prefer", names, index)
        if ch then
            sp.prefer = FIRST[i][1]
            Store.touch()
        end
    end)
end

local function spec_body(sp)
    kit.grid(2, function(i)
        if i == 1 then
            W.text(sp, "name", "Name")
            tier_fields(sp)
            first_field(sp)
            W.toggle(sp, "keep", "Never sell these")
        else
            W.segmented(sp, "rarity", "Rarity", { "normal", "magic", "rare" })
            W.toggle(sp, "preroll", "Craft them", "Until rarity, values and mods fit")
            W.toggle(sp, "exalt", "Use Exalted Orbs")
            kit.reveal("exalt", sp.exalt == true, function()
                if not sp.exalt_max then sp.exalt_max = 6 end
                W.number(sp, "exalt_max", "Up to", { min = 4, max = 6, unit = "mods" })
            end)
            W.toggle(sp, "vaal", "Corrupt with a Vaal Orb")
            W.toggle(sp, "omen_rolling", "Swap bad mods", "With Chaos Orbs and omens")
            kit.reveal("omens", sp.omen_rolling == true, function()
                Choices.pick(sp, "omens", "Omens", "omen", { detail = "Up to " .. Ways.MAX_OMENS })
            end)
        end
    end, { min = 320 })
    local theme = core.ui.theme()
    kit.section("It must have at least")
    kit.grid(#VALUES, function(i)
        local v = VALUES[i]
        W.number(sp, v[1], v[2], { min = 0, max = v[3], step = 5, unit = "%" })
    end, { min = 320 })
    kit.section("Mods")
    Choices.pick(sp, "required", "Must have", "waystone", { placeholder = "None", color = theme.success })
    Choices.pick(sp, "blacklist", "Must not have", "waystone", { placeholder = "None", color = theme.error })
end

local function spec_card(dm)
    kit.card("Which waystones does it use?", function()
        W.segmented(dm, "spec_list", "For", { "Normal", "Attempted" }, "Attempted = maps it already tried once")
        local attempted = dm.spec_list == "Attempted"
        local list = attempted and Ways.attempted_list(dm) or dm.specs
        kit.text(attempted and #list == 0 and "Nothing here, so tried maps use the normal list." or "It takes the first one that fits, from top to bottom. Drag to reorder.", { muted = true })
        local rows = {}
        for i, sp in ipairs(list) do
            rows[i] = { key = spec_key(sp), title = tostring(sp.name), sub = spec_text(sp), picture = "waystone", icon = "map", enabled = sp.enabled ~= false }
        end
        local event = RowList.draw("specs", rows, { open = open_spec, body = function(i) spec_body(list[i]) end })
        if event then
            local changed
            open_spec, changed = RowList.apply(event, list, open_spec)
            if changed then Store.touch() end
        end
        if kit.button("Add waystones", { kind = "secondary", icon = "plus" }) then
            local sp = { name = "New waystones", tiers = "1-16", rarity = "rare", required = "", blacklist = "", preroll = false, exalt = false, prefer = "highest", keep = false }
            list[#list + 1] = sp
            open_spec = spec_key(sp)
            Store.touch()
        end
    end)
end

local function draw_waystones(dm)
    kit.columns({ 2, 1 }, function(col)
        if col == 1 then
            spec_card(dm)
            return
        end
        kit.card("Where they come from", function()
            Parts.intro("alchemy", "map", "Waystones and the currency to craft them are taken from your stash.")
            W.tabs(dm, "waystone_tabs", "Waystone tabs", nil, "Every map tab")
            W.toggle(dm, "stash_currency", "Take currency from the stash")
            W.toggle(dm, "preroll_stash", "Craft some in advance", "Off = crafts one when none fits")
            kit.reveal("preroll", dm.preroll_stash == true, function()
                W.number(dm, "preroll_cap", "At most", { min = 1, max = 60, unit = "waystones" })
            end)
        end)
        kit.card("What it does with the rest", function()
            Choices.pick(dm, "global_blacklist", "Mods it never runs", "waystone", { placeholder = "None", color = core.ui.theme().error, detail = "For all waystones" })
            W.toggle(dm, "vendor_blacklisted", "Sell those")
            W.toggle(dm, "vendor_unmatched", "Sell what fits nothing", "Waystones that are not in your list")
        end)
    end)
end

local function tablet_text(t)
    local parts = { t.type and t.type ~= "" and t.type ~= "Any" and t.type .. " tablets" or "Any tablet" }
    local with, without = Choices.describe("tablet", t.contains), Choices.describe("tablet", t.blacklist)
    if with then parts[#parts + 1] = "with " .. with end
    if without then parts[#parts + 1] = "without " .. without end
    if t.optional == false then parts[#parts + 1] = "no map without it" end
    return table.concat(parts, ",  ")
end

local function tablet_type(t)
    local known = {}
    for i, name in ipairs(TABLET_TYPES) do known[i] = name end
    local current = t.type and t.type ~= "" and t.type or "Any"
    if not table.find(known, current) then known[#known + 1] = current end
    W.choice(t, "type", "Kind", known)
end

local function draw_tablets(dm)
    kit.columns({ 2, 1 }, function(col)
        if col == 1 then
            kit.card("Which tablets go into the map device?", function()
                local set = TABLET_SETS[1]
                if EF and dm.strategy == EF.NAME then
                    local names = {}
                    for i, x in ipairs(TABLET_SETS) do names[i] = x.title end
                    local picked, now_set = kit.segmented("tablet_set", names, tablet_set)
                    if picked then tablet_set = now_set end
                    set = TABLET_SETS[tablet_set]
                    if set.own then
                        W.toggle(dm, set.own, "Own tablets here", set.text)
                        if dm[set.own] ~= true then
                            kit.text("Uses the normal tablets.", { muted = true })
                            return
                        end
                    end
                    kit.space(4)
                end
                local list = dm[set.list]
                local rows = {}
                for i, t in ipairs(list) do
                    rows[i] = {
                        key = set.list .. i, title = "Slot " .. i, sub = t.enabled and tablet_text(t) or "Stays empty", enabled = t.enabled == true,
                        picture = TABLET_PICTURES[tostring(t.type or ""):lower()] or "tablet", icon = "layers", fixed = true,
                    }
                end
                local event = RowList.draw(set.list, rows, { open = open_tablet, body = function(i)
                    local t = list[i]
                    tablet_type(t)
                    Choices.pick(t, "contains", "Must have", "tablet", { placeholder = "Anything", color = core.ui.theme().success })
                    Choices.pick(t, "blacklist", "Must not have", "tablet", { placeholder = "None", color = core.ui.theme().error })
                    Choices.add_name(t, "contains", "Unique tablet", "Type its name and press Enter")
                    W.toggle(t, "optional", "Run the map without it", "When there is none left")
                    W.toggle(t, "roll", "Improve it with currency")
                    W.segmented(t, "regal", "Use Regal Orbs", { "off", "match", "complete" })
                end })
                if event then
                    local changed
                    open_tablet, changed = RowList.apply(event, list, open_tablet)
                    if changed then Store.touch() end
                end
            end)
            return
        end
        kit.card("Where they come from", function()
            Parts.intro("tablet", "layers", "Tablets make a map better. Without a stash tab it only uses those in your inventory.")
            W.tabs(dm, "tablet_tabs", "Tablet tabs", nil, "Inventory only")
            W.segmented(dm, "tablet_exalt", "Use Exalted Orbs", { "off", "matching", "potential" }, "potential = also when they could still get the mods you want")
        end)
    end)
end

function M.areas()
    local out = {}
    local function at(name, i, draw)
        out[#out + 1] = { name = name, draw = function() draw(Store.module("device")) end, open = function() view = i end }
    end
    at(VIEWS[1], 1, function(dm)
        goal_card(dm)
        draw_picks(dm)
        opening_card(dm)
    end)
    for _, name in ipairs(Atlas.STRATEGIES) do
        local look = GOALS[name] or { title = name }
        if GOAL_SETTINGS[name] or WALK_LIMIT[name] or RETRY_COST[name] then at("Goal: " .. look.title, 1, function(dm) goal_settings(dm, look, name) end) end
    end
    at(VIEWS[2], 2, draw_waystones)
    at(VIEWS[3], 3, draw_tablets)
    at(VIEWS[4], 4, Shop.draw)
    return out
end

function M.draw()
    local dm = Store.module("device")
    local ch, v = kit.segmented("maps_view", VIEWS, view)
    if ch then view = v end
    kit.space(4)
    if view == 1 then
        draw_goals(dm)
    elseif view == 2 then
        draw_waystones(dm)
    elseif view == 3 then
        draw_tablets(dm)
    else
        Shop.draw()
    end
end

function M.open(name)
    view = table.find(VIEWS, name) or view
end

return M
