local Engine = require("engine")
local Overlay = require("overlay")
local Page = require("page")

local DEFAULTS = { auto = false, max_each = 0, budget = 0, panel = true }

local cfg = core.storage.get("config") or {}
for k, v in pairs(DEFAULTS) do
    if cfg[k] == nil then cfg[k] = v end
end

local history = core.storage.get("history") or {}

local function save()
    core.storage.set("config", cfg)
end

local function save_history()
    core.storage.set("history", history)
end

Engine.setup(cfg, history, save_history)
Overlay.setup(cfg, save)
Page.setup(cfg, save, function()
    table.clear(history)
    save_history()
end)

local in_game = false

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    if in_game then Engine.tick(core.get_update_time()) end
end

function on_area_change()
    Engine.area_changed()
end

function on_render()
    if not in_game then return end
    if core.render.set_depth then core.render.set_depth("top") end
    Overlay.render()
end

function on_workspace()
    Page.draw()
end
