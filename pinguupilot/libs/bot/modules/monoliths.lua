local Pickup = require("bot.pickup")

local RUNE_ROCK = "Metadata/Terrain/Gallows/Leagues/StoneCircle/Objects/RuneRock"

local function active_value(e)
    local ok, states = pcall(e.get_state_machine, e)
    if ok and type(states) == "table" then return tonumber(states.active) or 0 end
    return 0
end

local function targetable(e)
    local ok, v = pcall(e.is_targetable, e)
    return ok and v == true
end

return Pickup.module({
    id = "monoliths",
    name = "Runed Monoliths",
    icon = "landmark",
    default_on = false,
    text = "Activates Runed Monoliths.",
    priority = "monoliths", priority_label = "Runed Monolith", priority_default = 1.0,
    defaults = { enabled = false, radius = 200 },
    scan = function(ctx, mc)
        local out = {}
        for _, e in ipairs(core.object_manager.get_entities({ path_prefix = RUNE_ROCK, max_distance = mc.radius }) or {}) do
            local okP, path = pcall(e.get_path, e)
            local tail = okP and type(path) == "string" and path:sub(#RUNE_ROCK + 1) or nil
            if (tail == "" or (tail and tail:sub(1, 1) == "@")) and targetable(e) and active_value(e) < 1 then
                local row = Pickup.entity_row(e, "Runed Monolith", 100)
                if row then out[#out + 1] = row end
            end
        end
        return out
    end,
    finished = function(e)
        return not targetable(e) or active_value(e) >= 1
    end,
    max_sends = 6,
    settings = function(mc, W)
        W.number(mc, "radius", "Search radius", { min = 20, max = 400, unit = "cells" })
    end,
})
