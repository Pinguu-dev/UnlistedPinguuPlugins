local new_engine = require("engine")
local new_page = require("page")
local Waystones = require("waystones")
local Tablets = require("tablets")
local new_stats = require("stats")
local new_stats_page = require("statspage")
local new_stage = require("stage")
local new_slots = require("slots")

local kit = core.ui.kit
local VISIBLE_MS = 2000

local function config(key, defaults, tables)
    local cfg = core.storage.get(key) or {}
    for k, v in pairs(defaults) do
        if cfg[k] == nil then cfg[k] = v end
    end
    for _, k in ipairs(tables) do cfg[k] = cfg[k] or {} end
    return cfg
end

local waystone_cfg = config("config", { goal = "juice", chaos = false, chaos_max = 3, blind = false, regex = "", tiers = { [13] = true, [14] = true, [15] = true } }, { "banned", "caps", "want_mods", "want_bonus" })
local tablet_cfg = config("tablets", { goal = "juice", chaos = false, chaos_max = 3, regex = "", careful = false, want_count = 1 }, { "banned", "caps", "want_mods", "want_bonus" })
if not tablet_cfg.types then
    tablet_cfg.types = {}
    for _, t in ipairs(Tablets.TYPES) do tablet_cfg.types[t.key] = true end
end

for _, cfg in ipairs({ waystone_cfg, tablet_cfg }) do
    cfg.sort = cfg.sort or { on = false, good = false, bad = false }
end

if not waystone_cfg.score then
    waystone_cfg.score = { on = false, min = 100, weights = { pack_size = 3, monster_effectiveness = 2, monster_rarity = 2, item_rarity = 2, waystone_drop_chance = 0 } }
end

local speed = config("speed", { auto = true, learned = 30, rate = 40 }, {})
local numbers = config("stats", {}, { "waystones", "tablets" })

local function save_speed()
    core.storage.set("speed", speed)
end

local function save_numbers()
    core.storage.set("stats", numbers)
    save_speed()
end

local slot_book = config("slots", {}, {})
local stats = { new_stats(numbers.waystones, waystone_cfg, save_numbers), new_stats(numbers.tablets, tablet_cfg, save_numbers) }
local engines = { new_engine(Waystones, waystone_cfg, speed, stats[1]), new_engine(Tablets, tablet_cfg, speed, stats[2]) }

local function saver(key, cfg, engine)
    return function()
        core.storage.set(key, cfg)
        engine.changed()
    end
end

local pages = {
    new_page(engines[1], Waystones, waystone_cfg, saver("config", waystone_cfg, engines[1]), engines[2], speed, save_speed),
    new_page(engines[2], Tablets, tablet_cfg, saver("tablets", tablet_cfg, engines[2]), engines[1], speed, save_speed),
    new_stats_page({ { title = "Waystones", recipe = Waystones, stats = stats[1] }, { title = "Tablets", recipe = Tablets, stats = stats[2] } }),
    new_slots(engines[1], Waystones, waystone_cfg, engines[2], slot_book, function() core.storage.set("slots", slot_book) end),
}
local SLOTS = 4

local tab = 1
local seen_at = -math.huge
local hud = core.hud.panel({ id = "progress", title = "Waystone Altar", x = 24, y = 220, width = 280 })

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    local now = core.get_update_time()
    for i, engine in ipairs(engines) do
        if engine.busy() or (i == tab or i == 1 and tab == SLOTS) and now - seen_at < VISIBLE_MS then engine.tick(now) end
    end
end

function on_stash_changed(changed)
    for _, engine in ipairs(engines) do engine.stash_changed(changed.record) end
end

function on_inventory_changed(inventory)
    if inventory ~= "main" then return end
    for _, engine in ipairs(engines) do engine.bag_changed() end
end

function on_stage_change(stage)
    if stage ~= core.stage.LOGIN then return end
    for _, engine in ipairs(engines) do engine.dropped() end
    save_speed()
end

function on_area_change()
    for _, engine in ipairs(engines) do engine.area_changed() end
end

local minis = { new_stage(engines[1], Waystones), new_stage(engines[2], Tablets) }

function on_render()
    for i, engine in ipairs(engines) do
        local run = engine.run
        if run then hud:canvas(64, function(p) minis[i].mini(p, run, engine.speed_now()) end) end
    end
end

function on_workspace()
    seen_at = core.get_update_time()
    kit.heading("Waystone Altar", { icon = "map" })
    local changed, i = kit.tabs("kind", { "Waystones", "Tablets", "Statistics", "Slots" }, tab)
    if changed then tab = i end
    kit.space(6)
    pages[tab].draw()
end
