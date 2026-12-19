local Pickup = require("bot.pickup")

return Pickup.module({
    remember = false,
    id = "checkpoints",
    name = "Checkpoints",
    icon = "flag",
    default_on = false,
    text = "Activates checkpoints close to the way, so a death costs less walking.",
    priority = "checkpoints", priority_label = "Checkpoint Activating", priority_default = 0.5,
    defaults = { enabled = false, radius = 25 },
    scan = function(ctx, mc)
        local out = {}
        for _, e in ipairs(core.object_manager.get_entities({ has_type = "checkpoint", max_distance = mc.radius }) or {}) do
            local it = e:get_interaction()
            if e:is_targetable() ~= false and (not it or it.enabled ~= false) then
                out[#out + 1] = Pickup.entity_row(e, "Checkpoint", 60)
            end
        end
        return out
    end,
    finish_after_send = true,
    max_sends = 1,
    settings = function(mc, W)
        W.number(mc, "radius", "Only within", { min = 5, max = 100, unit = "cells" })
    end,
})
