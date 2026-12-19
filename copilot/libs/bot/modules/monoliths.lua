local Pickup = require("bot.pickup")

return Pickup.module({
    id = "monoliths",
    name = "Runed Monoliths",
    icon = "landmark",
    default_on = false,
    text = "Activates monoliths and similar objects the game marks as interactable (not essences).",
    priority = "monoliths", priority_label = "Runed Monolith", priority_default = 1.0,
    defaults = { enabled = false, radius = 60 },
    scan = function(ctx, mc)
        local out = {}
        for _, e in ipairs(core.object_manager.get_entities({ has_type = "monolith", max_distance = mc.radius }) or {}) do
            local path = tostring(e:get_path() or "")
            if not path:find("Essence", 1, true) and e:is_targetable() ~= false then
                local it = e:get_interaction()
                if not it or it.enabled ~= false then out[#out + 1] = Pickup.entity_row(e, "Monolith", 95) end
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
