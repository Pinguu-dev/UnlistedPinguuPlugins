local Bot = require("bot.init")
local Store = require("bot.store")
local Tasks = require("bot.tasks")
local Move = require("bot.move")
local Overlay = require("bot.overlay")
local Lock = require("bot.baglock")
local Picker = require("bot.markpicker")
local EvadeView = require("bot.evade.view")

local UI = {}

local picker_error = nil
local overlay_error = nil
local evade_error = nil

local function draw_evade()
    local me = core.object_manager.get_local_player()
    local p = me and me:get_world_position()
    if p then EvadeView.draw(Bot.engine, Store.cfg().overlay, core.get_update_time(), p.x, p.y) end
end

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
    if Bot.phase == "map" then
        local okE, errE = pcall(draw_evade)
        if not okE and evade_error ~= tostring(errE) then
            evade_error = tostring(errE)
            core.log_warning("Bot: evade marks: " .. evade_error)
        end
    end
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
            local ahead = {}
            for i = first, #Move.path do
                local c = Move.path[i]
                if (i - first) % 2 == 0 or c.via or i == #Move.path then ahead[#ahead + 1] = c end
                if c.via then break end
            end
            if #ahead > 1 then wp:path(ahead, { grid = true, material = "light", width = 7, glow = 9, color = theme.accent }) end
        end
    end
    if way and cur and cur.cell then
        local w = core.nav.grid_to_world(cur.cell.x, cur.cell.y)
        if w then
            wp:ring(w.x, w.y, 40, { material = "light", width = 6, glow = 12, color = theme.accent })
            wp:text(w.x, w.y, Overlay.task_title(cur.label), { size = 14, font = "semibold", color = theme.accent, lift = 160 })
        end
    end
    for _, f in ipairs(drops) do
        local w = core.nav.grid_to_world(f.x, f.y)
        if w then wp:ring(w.x, w.y, 25, { material = "light", width = 4, glow = 7, color = { 255, 210, 90, 255 } }) end
    end
end

return UI
