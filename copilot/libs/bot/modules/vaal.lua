local Pickup = require("bot.pickup")

return Pickup.module({
    id = "vaal",
    name = "Vaal Temple",
    icon = "pyramid",
    text = "Lights Vaal beacons it finds in the map.",
    priority = "vaal", priority_label = "Vaal Temple: Clear Vaal Beacons", priority_default = 1.0,
    defaults = { enabled = true, radius = 80 },
    scan = function(ctx, mc)
        local out = {}
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Beacon", max_distance = mc.radius }) or {}) do
            if e:get_kind() ~= "monster" and e:is_targetable() ~= false then
                local it = e:get_interaction()
                if not it or it.enabled ~= false then out[#out + 1] = Pickup.entity_row(e, "Vaal beacon", 100) end
            end
        end
        return out
    end,
    finished = function(e)
        local it = e:get_interaction()
        return e:is_targetable() == false or (it ~= nil and it.enabled == false)
    end,
    finish_after_send = true,
    max_sends = 3,
    settings = function(mc, W)
        W.number(mc, "radius", "Search radius", { min = 20, max = 200, unit = "cells" })
    end,
})
