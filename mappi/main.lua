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

local function draw_pinguu_overlay()
    if in_game then Overlay.render() end
end

function on_workspace()
    Page.draw()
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
