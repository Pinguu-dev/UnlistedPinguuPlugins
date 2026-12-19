local Move = require("bot.move")

local M = {
    id = "breach",
    name = "Breach",
    icon = "circle-dot",
    scope = "map",
    text = "Opens breaches by walking into the hand and stays inside the circle while it is open, so packs keep coming.",
    defaults = { enabled = true, stay_inside = true },
    priorities = { { key = "breach", label = "Breach: Breach", default = 1.0 } },
}

local function entries()
    local list = core.league.breach.get_entries()
    return type(list) == "table" and list or {}
end

function M.propose(ctx, out)
    for _, b in ipairs(entries()) do
        if b.status == "not_started" or b.status == "started" or b.status == "stable" then
            local cell = { x = b.x, y = b.y }
            local base = b.status == "not_started" and 110 or 160
            out[#out + 1] = {
                key = "breach:" .. tostring(b.index), kind = "breach", label = b.status == "not_started" and "Open breach" or "Clear breach",
                cell = cell, data = b, repeatable = false, interrupt = b.status ~= "not_started",
                score = ctx.score(base, ctx.priority("breach"), Move.dist(ctx.pos, cell)),
            }
        end
    end
end

function M.run(task, ctx)
    local cur = nil
    for _, b in ipairs(entries()) do
        if b.index == task.data.index then cur = b end
    end
    if not cur or cur.status == "finished" or cur.status == "collapsing" then return "done", "breach closed" end
    local center = { x = cur.x, y = cur.y }
    if cur.status == "not_started" then
        local res, why = Move.to(ctx, center, task.key, { near = 2 })
        if res == "fail" then return "fail", why end
        return "running", "walking into the hand"
    end
    local mc = ctx.mcfg(M.id)
    local radius = math.max(10, (cur.radius or 40) * 0.5)
    if mc.stay_inside and Move.dist(ctx.pos, center) > radius then
        Move.to(ctx, center, task.key, { near = radius * 0.6 })
        return "running", "back into the breach"
    end
    return "running", "fighting in the breach"
end

function M.settings(mc, W)
    W.toggle(mc, "stay_inside", "Stay inside the circle", "Keeps the bot in the breach until it closes")
end

return M
