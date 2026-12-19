local Pickup = require("bot.pickup")

local KIND_LABEL = { start = "Abyss start", node = "Abyss crack", crack = "Abyss crack", chest = "Abyssal Trove", crystal = "Abyss crystal", depths_portal = "Abyssal Depths" }

return Pickup.module({
    id = "abyss",
    name = "Abyss",
    icon = "mountain",
    text = "Walks the Abyss cracks so the pits open, opens Abyssal Troves and can enter the Abyssal Depths.",
    priority = "abyss", priority_label = "Abyss Pits", priority_default = 1.4,
    defaults = { enabled = true, troves = true, enter_depths = false },
    scan = function(ctx, mc)
        local out = {}
        if core.league.abyss.get_objects then
            for _, o in ipairs(core.league.abyss.get_objects() or {}) do
                local e = o.entity
                local k = o.kind
                local want = (k == "start" or k == "node" or k == "crack" or k == "crystal")
                    or (k == "chest" and mc.troves)
                    or (k == "depths_portal" and mc.enter_depths)
                if e and want and e:is_targetable() ~= false then
                    local opened = k == "chest" and (e:is_opened() == true)
                    if not opened then out[#out + 1] = Pickup.entity_row(e, KIND_LABEL[k] or "Abyss", k == "chest" and 120 or 100, { kind = k }) end
                end
            end
            return out
        end
        local s = core.league.abyss.get_state()
        if not s or not s.possible then return out end
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Abyss", max_distance = 120 }) or {}) do
            local kind = e:get_kind()
            local path = tostring(e:get_path() or "")
            local depths = kind == "portal" or kind == "transition"
            if kind ~= "monster" and kind ~= "item" and kind ~= "chest" and e:is_targetable() ~= false and (not depths or mc.enter_depths) then
                local it = e:get_interaction()
                if it and it.enabled ~= false then
                    out[#out + 1] = Pickup.entity_row(e, depths and "Abyssal Depths" or "Abyss crack", 100, { kind = depths and "depths_portal" or "crack", path = path })
                end
            end
        end
        return out
    end,
    finished = function(e, task)
        if task.data and task.data.kind == "chest" then return e:is_opened() == true end
        return e:is_targetable() == false
    end,
    finish_after_send = true,
    max_sends = 4,
    settings = function(mc, W)
        W.toggle(mc, "troves", "Open Abyssal Troves")
        W.toggle(mc, "enter_depths", "Enter Abyssal Depths", "Leaves the map for the depths area and comes back through its exit")
    end,
})
