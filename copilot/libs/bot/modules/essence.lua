local Pickup = require("bot.pickup")
local Items = require("bot.items")

local function find(e)
    for _, m in ipairs(core.league.essence.get_monoliths() or {}) do
        if m.entity and m.entity:get_id() == e:get_id() then return m end
    end
    return nil
end

return Pickup.module({
    id = "essence",
    name = "Essences",
    icon = "gem",
    text = "Frees essence monsters. Can corrupt them with a Vaal Orb first.",
    priority = "essence", priority_label = "Essence", priority_default = 1.0,
    defaults = { enabled = true, corrupt = false, keep = 5 },
    scan = function(ctx, mc)
        local out = {}
        for _, m in ipairs(core.league.essence.get_monoliths() or {}) do
            if m.entity and not m.released then
                local names = {}
                for _, es in ipairs(m.essences or {}) do names[#names + 1] = tostring(es.name) end
                local row = Pickup.entity_row(m.entity, "Essence: " .. table.concat(names, ", "), 110)
                if row then
                    if math.sqrt((row.x - ctx.pos.x) ^ 2 + (row.y - ctx.pos.y) ^ 2) <= 40 then
                        row.interrupt = true
                        row.base = 500
                    end
                    out[#out + 1] = row
                end
            end
        end
        return out
    end,
    finished = function(e)
        local m = find(e)
        return m == nil or m.released == true
    end,
    run = function(e, task, ctx)
        local mc = ctx.mcfg("essence")
        local m = find(e)
        if mc.corrupt and m and not m.corrupted and (m.corruptions_left or 1) > 0 and not task.state.corrupted then
            local orb = Items.find("Vaal Orb")
            if orb and Items.count("Vaal Orb") > mc.keep then
                local p = e:get_position()
                if p and ctx.move.dist(ctx.pos, p) > 18 then
                    ctx.move.to(ctx, p, task.key, { near = 14 })
                    return "running", "walking to the essence"
                end
                if ctx.act.every("vaal:" .. task.key, 800, ctx.now) then
                    task.state.corrupted = true
                    core.inventory.use_on_entity("main", orb, e, { queued = true })
                end
                return "running", "corrupting"
            end
        end
        local res, why = ctx.act.interact(ctx, e, task.key, { force = true, retry_ms = 400 })
        if res == "fail" then return "fail", why end
        if res == "sent" then task.state.clicks = (task.state.clicks or 0) + 1 end
        return "running", "freeing (" .. tostring(task.state.clicks or 0) .. " clicks)"
    end,
    settings = function(mc, W)
        W.toggle(mc, "corrupt", "Corrupt essences", "Uses a Vaal Orb on the monolith before freeing it")
        W.number(mc, "keep", "Keep at least", { min = 0, max = 100, unit = "Vaal Orbs" })
    end,
})
