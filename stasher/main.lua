local Engine = require("engine")
local Ui = require("ui")
local Button = require("button")

local DEFAULTS = { affinity = true, rest = "", tidy = false, close = false, delay = 60, sort_mode = "smart", sort_fill = "col_major", next_uid = 1 }

local cfg = core.storage.get("config") or {}
for k, v in pairs(DEFAULTS) do
    if cfg[k] == nil then cfg[k] = v end
end
cfg.rules = cfg.rules or {}
cfg.locked = cfg.locked or {}

local function save()
    core.storage.set("config", cfg)
    Engine.changed()
end

Engine.setup(cfg, core.storage.get("tabs") or {}, function(tabs) core.storage.set("tabs", tabs) end)
Ui.setup(cfg, save)

local keys = {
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
end

local hud = core.hud.panel({ id = "progress", title = "Stasher", x = 24, y = 160, width = 240 })

function on_render()
    local shown = Button.render()
    local job = Engine.job
    if not job or shown then return end
    hud:meter(job.text, job.total > 0 and job.done / job.total or 0, { text = job.total > 0 and (job.done .. " / " .. job.total) or "" })
end

function on_workspace()
    Ui.draw()
end
