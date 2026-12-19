local Pickup = require("bot.pickup")

local KNOWN_RADIUS = 25
local QUIET_MS = 10000

local known = { spots = {}, last = -math.huge }

local function near_known(p)
    for _, k in ipairs(known.spots) do
        local dx, dy = p.x - k.x, p.y - k.y
        if dx * dx + dy * dy <= KNOWN_RADIUS * KNOWN_RADIUS then return true end
    end
    return false
end

local function remember(p)
    if p and p.x then known.spots[#known.spots + 1] = { x = p.x, y = p.y } end
end

local function local_transition(e, area_id)
    local ok, t = pcall(e.get_area_transition, e)
    if not ok or not t then return nil end
    if t.disabled or t.ready == false then return nil end
    if t["local"] or t.kind == "teleport" or t.area == area_id then return t end
    return nil
end

local M = Pickup.module({
    remember = false,
    id = "transitions",
    name = "Stairs & Transitions",
    icon = "log-in",
    text = "Takes stairs, telepads and other crossings inside the map once, so the path search learns where they lead. Afterwards the bot uses them only when its way goes through them.",
    priority = "transitions", priority_label = "Stairs & Transitions", priority_default = 1.0,
    defaults = { enabled = true, radius = 60 },
    scan = function(ctx, mc)
        local out = {}
        if ctx.now - known.last < QUIET_MS then return out end
        local clear = ctx.bot.by_id.clear
        if clear and clear.floor_open() then return out end
        local area_id = ctx.area:get_id()
        for _, e in ipairs(core.object_manager.get_entities({ max_distance = mc.radius }) or {}) do
            local kind = e:get_kind()
            if kind ~= "monster" and kind ~= "item" and kind ~= "chest" and kind ~= "player" and kind ~= "npc" then
                local t = local_transition(e, area_id)
                local p = e:get_position()
                if t and not t.lands and p and not near_known(p) then
                    local name = e:get_name() or t.label or "Stairs"
                    out[#out + 1] = Pickup.entity_row(e, "Take " .. tostring(name), 120)
                end
            end
        end
        return out
    end,
    finished = function(e, task, ctx)
        local t = local_transition(e, ctx.area:get_id())
        if t == nil or t.lands ~= nil then
            remember(e:get_position())
            if t and t.lands then remember(t.lands) end
            return true
        end
        return false
    end,
    on_area = function()
        known = { spots = {}, last = -math.huge }
    end,
    finish_after_send = true,
    max_sends = 4,
    settings = function(mc, W)
        W.number(mc, "radius", "Search radius", { min = 20, max = 300, unit = "cells" })
    end,
})

function M.on_teleport(at)
    if not at then return end
    remember(at.from)
    remember(at.to)
    known.last = core.get_update_time()
end

return M
