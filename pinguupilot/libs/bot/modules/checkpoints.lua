local Pickup = require("bot.pickup")

local SKIP_AREAS = { IncursionTemple = true, IncursionTemplePresent = true }

local function checkpoint_state(e)
    local ok, states = pcall(e.get_state_machine, e)
    if ok and type(states) == "table" then return tonumber(states.checkpoint_state) end
    return nil
end

return Pickup.module({
    remember = false,
    id = "checkpoints",
    name = "Checkpoints",
    icon = "flag",
    default_on = false,
    text = "Activates checkpoints in the map.",
    priority = "checkpoints", priority_label = "Checkpoint Activating", priority_default = 0.5,
    defaults = { enabled = false, radius = 0 },
    scan = function(ctx, mc)
        local out = {}
        local okA, aid = pcall(function() return ctx.area and ctx.area:get_id() end)
        if okA and aid and SKIP_AREAS[aid] then return out end
        local radius = tonumber(mc.radius) or 0
        local filter = { has_type = "checkpoint" }
        if radius > 0 then filter.max_distance = radius end
        for _, e in ipairs(core.object_manager.get_entities(filter) or {}) do
            if checkpoint_state(e) == 0 then
                local row = Pickup.entity_row(e, "Checkpoint", 100)
                if row then out[#out + 1] = row end
            end
        end
        return out
    end,
    finished = function(e)
        local s = checkpoint_state(e)
        return s ~= nil and s ~= 0
    end,
    max_sends = 6,
    settings = function(mc, W)
        W.number(mc, "radius", "Only within", { min = 0, max = 400, unit = "cells", detail = "0 = every checkpoint the game has loaded" })
    end,
})
