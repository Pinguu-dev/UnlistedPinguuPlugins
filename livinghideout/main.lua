local V = require("vault")
local Stations = require("stations")
local Trip = require("trip")
local Holo = require("holo")
local Money = require("money")

local kit = core.ui.kit
local BLOCKERS = { "inventory", "stash", "guild_stash", "merchant_shop", "npc_dialog", "endgame_atlas", "atlas", "world_map", "passive_tree", "character", "purchase", "sell", "trade", "exchange", "skill_panel", "map_device" }
local LOOK_MS = 200

V.setup({
    list = function(league) return (core.storage.get("history") or {})[league] or {} end,
    store = function(league, list)
        local all = core.storage.get("history") or {}
        all[league] = list
        core.storage.set("history", all)
    end,
})

local cfg = core.storage.get("config") or { on = true, lane = true, off = {} }
cfg.off = cfg.off or {}
for _, s in ipairs(Stations.list) do s.on = not cfg.off[s.key] end

local next_key = core.ui.keybind({ id = "next_key", label = "Go to the next task", panel = "Hotkeys", default = 0, tooltip = "Walks to whatever is waiting for you in your hideout. Press again to stop." })
local bound = { vk = 0, handle = nil }

local home, blocked = false, false
local looked_at = -math.huge

local function save()
    core.storage.set("config", cfg)
end

local function go_next()
    if not home or not cfg.on or core.game_ui.is_open("chat") == true then return end
    if Trip.going then return Trip.stop() end
    local task = Stations.next_task()
    if task then Trip.start(task.key) end
end

local function bind()
    local vk = tonumber(next_key:get()) or 0
    if vk == bound.vk then return end
    if bound.handle then core.input.remove_key_callback(bound.handle) end
    bound.vk, bound.handle = vk, vk ~= 0 and core.input.on_key_press(vk, go_next) or nil
end

local function look()
    local area = core.object_manager.get_current_area()
    home = area ~= nil and area:is_hideout() == true
    blocked = false
    for _, name in ipairs(BLOCKERS) do
        local ok, open = pcall(core.game_ui.is_open, name)
        if ok and open == true then
            blocked = true
            return
        end
    end
end

local function leave()
    home = false
    Trip.stop()
    Stations.left()
end

function on_tick(stage)
    bind()
    if stage ~= core.stage.IN_GAME then
        if home then leave() end
        return
    end
    local now = core.get_update_time()
    if now - looked_at >= LOOK_MS then
        looked_at = now
        look()
    end
    if not home or not cfg.on then
        Trip.stop()
        return
    end
    Stations.tick(now)
    Trip.tick(now)
    Holo.tick(now, cfg.lane)
end

local function draw_pinguu_overlay()
    if home and cfg.on and not blocked then Holo.draw(true) end
end

function on_area_change()
    leave()
    looked_at = -math.huge
end

function on_stash_changed(tab)
    V.stash_changed(tab.record)
end

function on_inventory_changed(inventory)
    if inventory == "main" then V.bag_changed() end
end

function on_workspace()
    local th = core.ui.theme()
    kit.heading("Living Hideout", { icon = "sparkles" })
    kit.columns({ 1, 1, 1 }, function(i)
        local s = Stations.list[i]
        kit.card(s.label, function()
            kit.text(home and s.at and s.value or "Shown in your hideout", { color = s.task and th.accent or th.text })
            kit.text(home and s.at and s.text or home and "Not found here" or " ", { muted = true })
            kit.space(6)
            local ch, on = kit.toggle("Show this hologram", s.on)
            if ch then
                s.on = on
                cfg.off[s.key] = not on or nil
                save()
            end
            kit.space(4)
            local going = Trip.going and Trip.going.key == s.key
            if home and s.at and kit.button(going and "Stop" or "Walk there", { kind = going and "danger" or "secondary", icon = going and "x" or s.icon }) then Trip.start(s.key) end
        end)
    end)
    kit.space(10)
    kit.card("Look", function()
        local ch, on = kit.toggle("Holograms on", cfg.on)
        if ch then
            cfg.on = on
            save()
        end
        local ch2, lane = kit.toggle("Path of light to the next task", cfg.lane)
        if ch2 then
            cfg.lane = lane
            save()
        end
        kit.text("Click a hologram in your hideout to walk there and open it. They hide while a game window is open.", { muted = true })
        if V.ready and Money.divine then kit.text("Your vault: " .. Money.text(V.total), { muted = true }) end
    end)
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
