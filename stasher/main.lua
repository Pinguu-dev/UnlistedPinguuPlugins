local Engine = require("engine")
local Ui = require("ui")
local Button = require("button")
local Window = require("window")
local Recipe = require("sort.recipe")
local Groups = require("groups")

local DEFAULTS = { affinity = true, rest = "", tidy = false, close = false, delay = 60, next_uid = 1 }

local cfg = core.storage.get("config") or {}
for k, v in pairs(DEFAULTS) do
    if cfg[k] == nil then cfg[k] = v end
end
cfg.rules = cfg.rules or {}
cfg.locked = cfg.locked or {}
cfg.recipes = cfg.recipes or {}
cfg.groups = cfg.groups or {}
Groups.list = cfg.groups
if not cfg.recipe then
    cfg.recipe = Recipe.from_mode(cfg.sort_mode, cfg.sort_fill)
    cfg.sort_mode, cfg.sort_fill = nil, nil
end

local function save()
    core.storage.set("config", cfg)
    Engine.changed()
end

Engine.setup(cfg, core.storage.get("tabs") or {}, function(tabs) core.storage.set("tabs", tabs) end)
Ui.setup(cfg, save, Window.toggle)
Window.setup(cfg, save)
Button.setup(Window.toggle)

local keys = {
    {
        run = Window.toggle,
        field = core.ui.keybind({ id = "window_key", label = "Open Stasher", panel = "Hotkeys", default = 0, tooltip = "Shows or hides the Stasher window." }),
    },
    {
        run = Engine.start_stash,
        field = core.ui.keybind({ id = "stash_key", label = "Stash inventory", panel = "Hotkeys", default = 0, tooltip = "Opens the stash if one is near and puts everything away. Press again to stop." }),
    },
    {
        run = Engine.start_sort,
        field = core.ui.keybind({ id = "sort_key", label = "Tidy the open tab", panel = "Hotkeys", default = 0, tooltip = "Sorts the stash tab on screen. Press again to stop." }),
    },
}

local show_button = core.ui.checkbox({
    id = "bag_button", label = "Button in the inventory", panel = "In game", default = true,
    tooltip = "Shows a Stash inventory button under your bag in towns and hideouts",
})

local in_game = false

local function bind_keys()
    for _, k in ipairs(keys) do
        local vk = tonumber(k.field:get()) or 0
        if vk ~= k.vk then
            if k.handle then core.input.remove_key_callback(k.handle) end
            k.vk, k.handle = vk, nil
            if vk ~= 0 then
                k.handle = core.input.on_key_press(vk, function()
                    if in_game and core.game_ui.is_open("chat") ~= true then k.run() end
                end)
            end
        end
    end
end

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    bind_keys()
    if in_game then
        Engine.tick(core.get_update_time())
        Button.update(show_button:get())
    else
        Button.hide()
    end
end

function on_inventory_changed(inventory)
    if inventory == "main" then Engine.inventory_changed() end
end

function on_stash_changed(tab)
    Engine.stash_changed(tab.record)
end

function on_area_change()
    Engine.area_changed()
    Window.close()
end

local hud = core.hud.panel({ id = "progress", title = "Stasher", x = 24, y = 160, width = 240 })

local function draw_pinguu_overlay()
    if in_game and Window.shown then
        Window.render(core.get_update_time())
        return
    end
    local shown = Button.render()
    local job = Engine.job
    if not job or shown then return end
    hud:meter(job.text, job.total > 0 and job.done / job.total or 0, { text = job.total > 0 and (job.done .. " / " .. job.total) or "" })
end

function on_workspace()
    Ui.draw()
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
