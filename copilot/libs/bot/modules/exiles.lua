local Move = require("bot.move")

local M = {
    id = "exiles",
    name = "Rogue Exiles",
    icon = "user",
    scope = "map",
    text = "Hunts rogue exiles and tormented spirits.",
    defaults = { enabled = true, spirits = true },
    priorities = { { key = "exiles", label = "Rogue Exile", default = 1.0 } },
}

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    for _, row in ipairs(core.league.map_content.get() or {}) do
        local e = row.entity
        if e and (row.kind == "rogue_exile" or (row.kind == "tormented_spirit" and mc.spirits)) and e:is_alive() ~= false then
            local p = e:get_position()
            local id = e:get_id()
            if p and id and not ctx.bot.is_ignored(id) then
                out[#out + 1] = {
                    key = "exile:" .. id, kind = row.kind, label = (row.kind == "rogue_exile" and "Exile " or "Spirit ") .. tostring(row.name or ""),
                    entity_id = id, cell = p, score = ctx.score(105, ctx.priority("exiles"), Move.dist(ctx.pos, p)),
                }
            end
        end
    end
end

function M.run(task, ctx)
    local e = core.object_manager.get_entity(task.entity_id)
    if not e or e:is_alive() == false then return "done", "killed" end
    local p = e:get_position()
    if not p then return "fail", "lost" end
    local reach = task.kind == "tormented_spirit" and 3 or ctx.pilot.reach() * 0.7
    if Move.dist(ctx.pos, p) > reach then
        local res, why = Move.to(ctx, p, task.key, { near = reach })
        if res == "fail" then return "fail", why end
        return "running", "closing in"
    end
    return "running", task.kind == "tormented_spirit" and "touching the spirit" or "fighting"
end

function M.settings(mc, W)
    W.toggle(mc, "spirits", "Tormented spirits too", "Walks into them so they possess a monster")
end

return M
