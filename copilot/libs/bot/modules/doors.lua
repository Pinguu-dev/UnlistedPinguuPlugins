local Pickup = require("bot.pickup")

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
        local radius = ctx.bot.door_search and math.max(mc.radius, 120) or math.max(mc.radius, 60)
        for _, e in ipairs(core.object_manager.get_entities({ max_distance = radius }) or {}) do
            local kind = e:get_kind()
            if kind ~= "monster" and kind ~= "item" and kind ~= "player" and kind ~= "npc" and kind ~= "chest" and e:is_targetable() ~= false then
                local path = tostring(e:get_path() or "")
                local okT, t = pcall(e.get_transitionable, e)
                t = okT and t or nil
                local okI, it = pcall(e.get_interaction, e)
                it = okI and it or nil
                local okY, types = pcall(e.get_types, e)
                local blockage = false
                for _, ty in ipairs(okY and types or {}) do
                    if ty == "triggerable_blockage" then blockage = true end
                end
                local doorish = blockage or path:find("Door", 1, true) or path:find("Gate", 1, true) or path:find("Lever", 1, true)
                local closed = (t and not t.open and not t.locked) or (not t and it and it.enabled == true)
                local auto = path:find("ForceField", 1, true) or path:find("Barrier", 1, true) or path:find("Arena", 1, true)
                if doorish and closed and not auto and not path:find("Portal", 1, true) then
                    local row = Pickup.entity_row(e, "Open " .. tostring(e:get_name() or "door"), 200)
                    if row then
                        row.interrupt = true
                        out[#out + 1] = row
                    end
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
