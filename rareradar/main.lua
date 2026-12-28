local Hunt = require("hunt")
local Route = require("route")
local Chart = require("chart")
local Trace = require("trace")
local Side = require("side")

local kit = core.ui.kit
local DEFAULTS = { details = true, ground = true, uniques = false, alt = false, side = true, most = 5, top = 24 }
local RARE = { 255, 214, 92, 255 }

local cfg = core.storage.get("config") or {}
for k, v in pairs(DEFAULTS) do
    if cfg[k] == nil then cfg[k] = v end
end
local in_game = false

function on_tick(stage)
    in_game = stage == core.stage.IN_GAME
    if not in_game then return end
    local area = core.object_manager.get_current_area()
    if not area then return end
    local now = core.get_update_time()
    Hunt.tick(area, now, cfg.uniques)
    if not Hunt.me then return end
    Route.tick(now)
    Chart.tick(now)
end

local function draw_pinguu_overlay()
    if not in_game or not Hunt.me then return end
    Route.poll()
    if cfg.ground then Trace.draw() end
    Chart.draw(cfg)
    if cfg.side then Side.draw(cfg) end
end

function on_area_change()
    Hunt.leave()
    Route.reset()
    Chart.reset()
    Side.reset()
end

function on_entity_added(e)
    Hunt.added(e)
end

function on_entity_removed(id)
    Hunt.removed(id)
end

function on_entity_died(e)
    Hunt.died(e)
end

local function traits(rec)
    local out = {}
    for _, m in ipairs(rec.mods) do out[#out + 1] = m.text end
    return #out > 0 and table.concat(out, ", ") or "No modifiers"
end

local function setting(label, id)
    local changed, value = kit.toggle(label, cfg[id])
    if not changed then return end
    cfg[id] = value
    core.storage.set("config", cfg)
end

local function amount(label, id, opts)
    kit.field(label, function()
        local changed, value = kit.number(id, cfg[id], opts)
        if not changed then return end
        cfg[id] = value
        core.storage.set("config", cfg)
    end)
end

local function rares()
    if not in_game or #Hunt.order == 0 then
        kit.empty("target", in_game and "No rare monster seen yet" or "Not in game", in_game and "They show up here and on the map as soon as the game knows them." or nil)
        return
    end
    local list, picked = Hunt.order, nil
    for i, rec in ipairs(list) do
        if rec.id == Hunt.target then picked = i end
    end
    local clicked = kit.list("rares", #list, function(i)
        local rec = list[i]
        return { title = rec.name .. "  " .. math.floor(rec.far), detail = traits(rec), icon = "skull", icon_color = RARE }
    end, { selected = picked, fill = true })
    if clicked and list[clicked] then Hunt.choose(list[clicked].id) end
end

function on_workspace()
    kit.heading("Rare Radar", { icon = "target" })
    kit.columns({ 2, 1 }, function(i)
        if i == 1 then
            kit.card("Rares on this map", rares)
        else
            kit.card("Left edge", function()
                setting("Show the nearest rares", "side")
                amount("How many", "most", { min = 1, max = 8, step = 1 })
                amount("Distance from the top", "top", { min = 5, max = 60, step = 1, unit = "%" })
            end)
            kit.card("On the map", function()
                setting("Always show modifiers and buffs", "details")
                setting("Draw the route on the ground too", "ground")
                setting("Include unique monsters", "uniques")
                setting("Click only while I hold Alt", "alt")
                kit.space(8)
                kit.text("Click a rare at the left edge, on the map, the minimap or in this list to get the way to it. Click it again to clear the way.", { muted = true })
            end)
        end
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
