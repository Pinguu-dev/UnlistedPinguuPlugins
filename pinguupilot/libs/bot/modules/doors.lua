local Pickup = require("bot.pickup")

local WALK_KEEP_MS = 4000
local WALK_FACTOR = 1.6
local walks = {}
local walks_area = nil

local function short_walk(ctx, e, radius)
    local id, area = e:get_id(), ctx.area:get_instance_id()
    if walks_area ~= area then walks, walks_area = {}, area end
    local w = walks[id]
    if w and ctx.now - w.at < WALK_KEEP_MS then return w.near end
    local p = e:get_position()
    local cell = p and core.nav.find_walkable_cell(p.x, p.y, 10, { reachable = true })
    local cost = cell and core.nav.get_path_cost(cell, { max_cost = radius * WALK_FACTOR })
    walks[id] = { at = ctx.now, near = cost ~= nil and cost ~= false }
    return walks[id].near
end

return Pickup.module({
    remember = false,
    id = "doors",
    name = "Doors",
    icon = "door-open",
    text = "Opens closed doors, levers and gates close to you first, before anything else, so paths through them open up.",
    priority = "doors", priority_label = "Door Opening", priority_default = 3.0,
    defaults = { enabled = true, radius = 30 },
    scan = function(ctx, mc)
        local out = {}
        local area = core.object_manager.get_current_area()
        local aid = area and area:get_id() or ""
        if aid == "IncursionTemple" or aid == "IncursionTemplePresent" then return out end
        local radius = ctx.bot.door_search and math.max(mc.radius, 120) or math.max(mc.radius, 60)
        for _, e in ipairs(core.object_manager.get_entities({ max_distance = radius, has_type = "triggerable_blockage" }) or {}) do
            local kind = e:get_kind()
            local okY, types = pcall(e.get_types, e)
            local interactable = false
            for _, ty in ipairs(okY and types or {}) do
                if ty == "interactable" then interactable = true end
            end
            local okT, t = pcall(e.get_transitionable, e)
            t = okT and t or nil
            local okS, sm = pcall(e.get_state_machine, e)
            local explosion = okS and type(sm) == "table" and tonumber(sm.inherent_explosion_radius) or 0
            local path = tostring(e:get_path() or "")
            local auto = path:find("AutoDoor", 1, true) or path:find("ForceField", 1, true) or path:find("BossChainAnchor", 1, true) or path:find("4_5_1/Objects/PrisonDoorClosed", 1, true) or path:find("4_5_2/Objects/JusticeDoorLocked", 1, true)
            if interactable and kind ~= "chest" and kind ~= "npc" and e:is_targetable() == true and t and not t.open and not t.locked
                and explosion == 0 and not auto and (ctx.bot.door_search or short_walk(ctx, e, radius)) then
                local row = Pickup.entity_row(e, "Open " .. tostring(e:get_name() ~= "" and e:get_name() or "door"), 200)
                if row then
                    row.interrupt = true
                    out[#out + 1] = row
                end
            end
        end
        return out
    end,
    finished = function(e)
        local okT, t = pcall(e.get_transitionable, e)
        if okT and t then return t.open == true end
        local okI, it = pcall(e.get_interaction, e)
        return e:is_targetable() == false or (okI and it and it.enabled == false)
    end,
    finish_after_send = true,
    max_sends = 3,
    settings = function(mc, W)
        W.number(mc, "radius", "Search radius", { min = 10, max = 100, unit = "cells" })
    end,
})
