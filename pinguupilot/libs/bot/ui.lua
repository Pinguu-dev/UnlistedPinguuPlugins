local Bot = require("bot.init")
local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local Overlay = require("bot.overlay")
local Lock = require("bot.baglock")
local Picker = require("bot.markpicker")

local UI = {}

local picker_error = nil
local overlay_error = nil

function UI.render(theme)
    local exped = Bot.by_id.expedition
    if exped and exped.overlay then
        local ok, err = pcall(exped.overlay, theme)
        if not ok and exped.overlay_error ~= tostring(err) then
            exped.overlay_error = tostring(err)
            core.log_warning("Bot: expedition overlay: " .. tostring(err))
        end
    end
    local ok, err = pcall(Overlay.render, theme)
    if not ok and overlay_error ~= tostring(err) then
        overlay_error = tostring(err)
        core.log_warning("Bot: overlay: " .. overlay_error)
    end
    local okP, errP = pcall(Picker.render, theme)
    if not okP and picker_error ~= tostring(errP) then
        picker_error = tostring(errP)
        core.log_warning("Bot: picking maps: " .. picker_error)
    end
    local depth = core.render.set_depth
    if depth then depth("top") end
    Lock.render(theme)
    if depth then depth("world") end
    if not Bot.running then return end
    local cur = Tasks.current
    local way = Store.cfg().overlay.way
    local loot = Bot.by_id.loot
    local drops = loot and Store.module("loot").overlay and loot.visible() or {}
    if #drops == 0 and not (way and (Move.path and #Move.path > 1 or cur and cur.cell)) then return end
    local wp = core.render.world()
    if not wp then return end
    if way and Move.path and #Move.path > 1 then
        local me = core.object_manager.get_local_player()
        local pos = me and me:get_position()
        if pos then
            local first = Move.nearest_index(pos, Move.path)
            local near = {}
            for i = first, math.min(#Move.path, first + 80), 2 do near[#near + 1] = Move.path[i] end
            if #near > 1 then
                wp:path(near, { grid = true, width = 6, glow = 8, gradient = { { 255, 255, 255, 170 }, theme.accent }, flow = 300, flow_length = 90, fade_ends = 0.25 })
            end
        end
    end
    if way and cur and cur.cell then
        local w = core.nav.grid_to_world(cur.cell.x, cur.cell.y)
        if w then
            wp:ring(w.x, w.y, 60, { width = 5, glow = 14, color = theme.accent })
            wp:text(w.x, w.y, Overlay.task_title(cur.label), { size = 14, font = "semibold", color = theme.accent, lift = 160 })
        end
    end
    for _, f in ipairs(drops) do
        local w = core.nav.grid_to_world(f.x, f.y)
        if w then wp:ring(w.x, w.y, 25, { width = 3, glow = 6, color = { 255, 210, 90, 200 } }) end
    end
end

return UI
