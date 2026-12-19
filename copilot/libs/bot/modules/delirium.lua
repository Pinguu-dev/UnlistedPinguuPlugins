local Move = require("bot.move")

local M = {
    id = "delirium",
    name = "Delirium",
    icon = "cloud-fog",
    scope = "map",
    text = "Walks through the Delirium mirror so the fog starts.",
    defaults = { enabled = true, max_distance = 0 },
    priorities = { { key = "delirium", label = "Delirium Mirror", default = 4.0 } },
}

function M.propose(ctx, out)
    local s = core.league.delirium.get_state()
    if not s or not s.possible or not s.mirror or s.in_fog or (s.state and s.state ~= "ready") then return end
    local p = s.mirror:get_position()
    if not p then return end
    local mc = ctx.mcfg(M.id)
    local d = Move.dist(ctx.pos, p)
    if mc.max_distance > 0 and d > mc.max_distance then return end
    out[#out + 1] = {
        key = "delirium_mirror", kind = "mirror", label = "Delirium mirror", cell = p,
        score = ctx.score(100, ctx.priority("delirium"), d),
    }
end

function M.run(task, ctx)
    local s = core.league.delirium.get_state()
    if not s or s.in_fog or (s.state and s.state ~= "ready") then return "done", "fog started" end
    local res, why = Move.to(ctx, task.cell, task.key, { near = 1.5 })
    if res == "fail" then return "fail", why end
    if res == "arrived" and s.mirror then ctx.act.interact(ctx, s.mirror, task.key) end
    return "running", "walking through the mirror"
end

function M.settings(mc, W)
    W.number(mc, "max_distance", "Only mirrors within", { min = 0, max = 300, unit = "cells", detail = "0 = any distance" })
end

return M
