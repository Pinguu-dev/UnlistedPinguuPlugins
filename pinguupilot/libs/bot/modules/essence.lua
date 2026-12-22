local Pickup = require("bot.pickup")
local Items = require("bot.items")

local VAAL = "Vaal Orb"
local CORRUPT_RANGE = 40
local MAX_ORB_SENDS = 3

local function find(e)
    local okI, id = pcall(e.get_id, e)
    if not okI then return nil end
    for _, m in ipairs(core.league.essence.get_monoliths() or {}) do
        if m.entity then
            local ok, mid = pcall(m.entity.get_id, m.entity)
            if ok and mid == id then return m end
        end
    end
    return nil
end

local function targetable(e)
    local ok, v = pcall(e.is_targetable, e)
    return ok and v ~= false
end

local function corrupt_step(e, m, task, ctx)
    local orb = Items.find(VAAL)
    if not orb then return nil end
    local p = ctx.act.position(e)
    if p and ctx.move.dist(ctx.pos, p) > CORRUPT_RANGE then
        local st, why = ctx.move.to(ctx, p, task.key, { near = CORRUPT_RANGE - 2 })
        if st == "fail" then return "fail", why end
        return "running", "moving to essence"
    end
    if task.state.orb_ticket then
        local r, w = core.inventory.poll_message(task.state.orb_ticket)
        if r == nil and w == "pending" then return "running", "corrupting essence" end
        task.state.orb_ticket = nil
        if r then
            task.state.orb_done = true
        else
            ctx.log_once("essence orb " .. tostring(w), "Bot: Vaal Orb on essence refused: " .. tostring(w))
        end
        return "running", "corrupting essence"
    end
    if ctx.act.every("vaal:" .. task.key, 700, ctx.now) then
        task.state.orb_sends += 1
        local r, w = core.inventory.use_on_entity("main", orb, e, { queued = true })
        if r and r.ticket then
            task.state.orb_ticket = r.ticket
        elseif r then
            task.state.orb_done = true
        else
            ctx.log_once("essence orb " .. tostring(w), "Bot: Vaal Orb on essence refused: " .. tostring(w))
        end
    end
    return "running", "corrupting essence"
end

return Pickup.module({
    id = "essence",
    name = "Essences",
    icon = "gem",
    text = "Opens essences. Can corrupt them with a Vaal Orb first.",
    priority = "essence", priority_label = "Essence", priority_default = 1.0,
    defaults = { enabled = true, corrupt = false, keep = 5 },
    scan = function(ctx, mc)
        local out = {}
        for _, m in ipairs(core.league.essence.get_monoliths() or {}) do
            if m.entity and not m.released and targetable(m.entity) then
                local names = {}
                for _, es in ipairs(m.essences or {}) do names[#names + 1] = tostring(es.name) end
                local row = Pickup.entity_row(m.entity, "Essence: " .. table.concat(names, ", "), 100)
                if row then out[#out + 1] = row end
            end
        end
        return out
    end,
    finished = function(e)
        local m = find(e)
        if m and m.released == true then return true end
        local me = core.object_manager.get_local_player()
        local a, b = me and me:get_position(), e:get_position()
        if not a or not b or (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 > 60 * 60 then return false end
        return not targetable(e)
    end,
    run = function(e, task, ctx)
        local mc = ctx.mcfg("essence")
        local m = find(e)
        task.state.orb_sends = task.state.orb_sends or 0
        if mc.corrupt and m and not m.corrupted and not task.state.orb_done and task.state.orb_sends < MAX_ORB_SENDS then
            local st, note = corrupt_step(e, m, task, ctx)
            if st then return st, note end
        end
        local res, why = ctx.act.interact(ctx, e, task.key, { force = true, retry_ms = 400 })
        if res == "fail" then return "fail", why end
        if res == "sent" then task.state.clicks = (task.state.clicks or 0) + 1 end
        return "running", "opening essence (" .. tostring(task.state.clicks or 0) .. " clicks)"
    end,
    settings = function(mc, W)
        W.toggle(mc, "corrupt", "Corrupt essences", "Uses a Vaal Orb on the essence before opening it, whenever one is in the inventory")
        if mc.corrupt then
            W.number(mc, "keep", "Minimum Vaal Orbs to restock", { min = 0, max = 100, unit = "Vaal Orbs" })
        end
    end,
})
