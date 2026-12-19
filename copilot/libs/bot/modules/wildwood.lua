local Move = require("bot.move")

local M = {
    id = "wildwood",
    name = "Wildwood",
    icon = "trees",
    scope = "map",
    text = "In the Wildwood it collects wisps and lights spirits by walking into them.",
    defaults = { enabled = true, range = 80 },
    priorities = {
        { key = "wildwood_wisps", label = "Wildwood: Wisps", default = 1.0 },
        { key = "wildwood_spirits", label = "Wildwood: Light Spirits", default = 8.0 },
    },
}

function M.propose(ctx, out)
    local s = core.league.azmeri.get_state()
    if not s or not s.in_wildwood then return end
    local mc = ctx.mcfg(M.id)
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = "Azmeri", max_distance = mc.range }) or {}) do
        local path = tostring(e:get_path() or "")
        local id, p = e:get_id(), e:get_position()
        local spirit = path:find("Spirit", 1, true) ~= nil
        local wisp = path:find("Wisp", 1, true) ~= nil or path:find("Dust", 1, true) ~= nil
        if id and p and (spirit or wisp) and e:get_kind() ~= "monster" and e:is_targetable() ~= false then
            out[#out + 1] = {
                key = "wildwood:" .. id, kind = "wildwood", label = spirit and "Light spirit" or "Wisp", entity_id = id, cell = p,
                score = ctx.score(100, ctx.priority(spirit and "wildwood_spirits" or "wildwood_wisps"), Move.dist(ctx.pos, p)),
            }
        end
    end
end

function M.run(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e or e:is_targetable() == false then return "done", "collected" end
    local res, why = Move.to(ctx, task.cell, task.key, { near = 2 })
    if res == "fail" then return "fail", why end
    if res == "arrived" then
        ctx.act.interact(ctx, e, task.key)
        task.state.n = (task.state.n or 0) + 1
        if task.state.n > 25 then return "fail", "no reaction" end
    end
    return "running", "walking in"
end

function M.settings(mc, W)
    W.number(mc, "range", "Search range", { min = 20, max = 200, unit = "cells" })
end

return M
