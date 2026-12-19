local Move = require("bot.move")

local KINDS = {
    { key = "grim", match = "Grim", label = "Grim Remnants", pri = "remnant_grim" },
    { key = "mana", match = "Mana", label = "Mana Remnants", pri = "remnant_mana" },
    { key = "life", match = "Life", label = "Life Remnants", pri = "remnant_life" },
    { key = "infusion", match = "Infusion", label = "Infusion Remnants", pri = "remnant_infusion" },
    { key = "chayula", match = "Chayula", label = "Flames of Chayula", pri = "remnant_chayula" },
}

local M = {
    id = "remnants",
    name = "Remnant Collecting",
    icon = "droplet",
    scope = "map",
    default_on = false,
    text = "Walks over remnants (Grim, Mana, Life, Infusion) and Flames of Chayula to collect them.",
    defaults = { enabled = false, range = 50, grim = true, mana = true, life = true, infusion = true, chayula = true },
    priorities = {
        { key = "remnant_grim", label = "Grim Remnant Collecting", default = 2.0 },
        { key = "remnant_mana", label = "Mana Remnant Collecting", default = 2.6 },
        { key = "remnant_life", label = "Life Remnant Collecting", default = 2.0 },
        { key = "remnant_infusion", label = "Infusion Remnant Collecting", default = 2.0 },
        { key = "remnant_chayula", label = "Flame of Chayula Collecting", default = 1.0 },
    },
}

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Remnant", max_distance = mc.range }) or {}) do
        local path = tostring(e:get_path() or "")
        for _, k in ipairs(KINDS) do
            if mc[k.key] and path:find(k.match, 1, true) then
                local p = e:get_position()
                local id = e:get_id()
                if p and id then
                    out[#out + 1] = { key = "remnant:" .. id, kind = "remnant", label = k.label, entity_id = id, cell = p,
                        score = ctx.score(100, ctx.priority(k.pri), Move.dist(ctx.pos, p)) }
                end
                break
            end
        end
    end
    if mc.chayula then
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Chayula", max_distance = mc.range }) or {}) do
            local p, id = e:get_position(), e:get_id()
            if p and id and e:get_kind() ~= "monster" then
                out[#out + 1] = { key = "remnant:" .. id, kind = "remnant", label = "Flame of Chayula", entity_id = id, cell = p,
                    score = ctx.score(100, ctx.priority("remnant_chayula"), Move.dist(ctx.pos, p)) }
            end
        end
    end
end

function M.run(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "collected" end
    local res, why = Move.to(ctx, task.cell, task.key, { near = 1.5 })
    if res == "fail" then return "fail", why end
    if res == "arrived" then
        task.state.ticks = (task.state.ticks or 0) + 1
        if task.state.ticks > 20 then return "fail", "did not collect" end
    end
    return "running", "collecting"
end

function M.settings(mc, W)
    W.number(mc, "range", "Collection range", { min = 10, max = 150, unit = "cells" })
    for _, k in ipairs(KINDS) do W.toggle(mc, k.key, "Collect " .. k.label) end
end

return M
