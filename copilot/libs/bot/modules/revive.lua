local Pickup = require("bot.pickup")

return Pickup.module({
    remember = false,
    id = "revive",
    name = "Party Revive",
    icon = "heart-pulse",
    text = "Revives dead party members next to you.",
    priority = "revive", priority_label = "Party Revive", priority_default = 1.0,
    defaults = { enabled = true, radius = 40 },
    scan = function(ctx, mc)
        local out = {}
        local me = ctx.me:get_id()
        for _, e in ipairs(core.object_manager.get_entities({ kind = "player", max_distance = mc.radius }) or {}) do
            if e:get_id() ~= me and e:is_alive() == false then
                out[#out + 1] = Pickup.entity_row(e, "Revive " .. tostring(e:get_name() or "player"), 150)
            end
        end
        return out
    end,
    finished = function(e) return e:is_alive() == true end,
    max_sends = 8,
    settings = function(mc, W)
        W.number(mc, "radius", "Search radius", { min = 10, max = 100, unit = "cells" })
    end,
})
