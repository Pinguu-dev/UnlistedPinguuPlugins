local new_engine = require("engine")
local new_page = require("page")
local Waystones = require("waystones")
local Tablets = require("tablets")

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

local waystone_cfg = config("config", { goal = "juice", chaos = false, chaos_max = 3, regex = "", tiers = { [13] = true, [14] = true, [15] = true } }, { "banned", "caps", "want_mods", "want_bonus" })
local tablet_cfg = config("tablets", { goal = "juice", chaos = false, chaos_max = 3, regex = "", careful = false, want_count = 1 }, { "banned", "caps", "want_mods", "want_bonus" })
if not tablet_cfg.types then
    tablet_cfg.types = {}
    for _, t in ipairs(Tablets.TYPES) do tablet_cfg.types[t.key] = true end
end

for _, cfg in ipairs({ waystone_cfg, tablet_cfg }) do
    cfg.sort = cfg.sort or { on = false, good = false, bad = false }
end

local engines = { new_engine(Waystones, waystone_cfg), new_engine(Tablets, tablet_cfg) }

local function saver(key, cfg, engine)
    return function()
        core.storage.set(key, cfg)
        engine.changed()
    end
end

local pages = {
    new_page(engines[1], Waystones, waystone_cfg, saver("config", waystone_cfg, engines[1]), engines[2]),
    new_page(engines[2], Tablets, tablet_cfg, saver("tablets", tablet_cfg, engines[2]), engines[1]),
}

local tab = 1
local seen_at = -math.huge
local hud = core.hud.panel({ id = "progress", title = "Waystone Altar", x = 24, y = 220, width = 240 })

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    local now = core.get_update_time()
    for i, engine in ipairs(engines) do
        if engine.busy() or i == tab and now - seen_at < VISIBLE_MS then engine.tick(now) end
    end
end

function on_stash_changed(changed)
    for _, engine in ipairs(engines) do engine.stash_changed(changed.record) end
end

function on_inventory_changed(inventory)
    if inventory ~= "main" then return end
    for _, engine in ipairs(engines) do engine.bag_changed() end
end

function on_area_change()
    for _, engine in ipairs(engines) do engine.area_changed() end
end

local function draw_pinguu_overlay()
    for _, engine in ipairs(engines) do
        local run = engine.run
        if run then
            local n = run.done + run.aside
            hud:meter(run.text, n / math.max(1, run.total), { text = n .. " / " .. run.total })
        end
    end
end

function on_workspace()
    seen_at = core.get_update_time()
    kit.heading("Waystone Altar", { icon = "map" })
    local changed, i = kit.tabs("kind", { "Waystones", "Tablets" }, tab)
    if changed then tab = i end
    kit.space(6)
    pages[tab].draw()
end

-- SDK 36: use the foreground layer for this plugin only. Restore the default
-- even if drawing returns early or raises an error, so other plugins are unaffected.
function on_render()
    local set_depth = core.render.set_depth
    if type(set_depth) ~= "function" then
        draw_pinguu_overlay()
        return
    end
    set_depth("top")
    local ok, err = pcall(draw_pinguu_overlay)
    set_depth()
    if not ok then error(err, 0) end
end
