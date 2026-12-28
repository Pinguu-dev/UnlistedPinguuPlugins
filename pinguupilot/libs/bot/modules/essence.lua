local Pickup = require("bot.pickup")
local Items = require("bot.items")
local Crystals = require("bot.crystals")
local Tasks = require("bot.tasks")

local VAAL = "Vaal Orb"
local CORRUPT_RANGE = 40
local MAX_ORB_SENDS = 3
local CLOSE_AFTER = 8
local FIRST_TRIES = 6
local RETRY_PAUSE_MS = 1500
local GIVE_UP_MS = 180000

local function find(e)
    return Crystals.get(e:get_id())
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
    on_area = Crystals.reset,
    scan = function(ctx, mc)
        local out = {}
        for id, c in pairs(Crystals.update(ctx.now, ctx.pos)) do
            if not c.opened and #c.names > 0 then
                out[#out + 1] = { id = id, x = c.x, y = c.y, label = "Essence: " .. table.concat(c.names, ", "), base = 100, hold = c.clicked_at ~= nil }
            end
        end
        return out
    end,
    finished = function(e, task, ctx)
        Crystals.update(ctx.now, ctx.pos)
        local c = find(e)
        return c ~= nil and c.opened == true
    end,
    unfinished = function(task, ctx)
        Crystals.update(ctx.now, ctx.pos)
        local c = Crystals.get(task.entity_id)
        return c ~= nil and not c.opened
    end,
    run = function(e, task, ctx)
        local mc = ctx.mcfg("essence")
        local m = find(e)
        local clicks = m and m.clicks or 0
        if m and m.clicked_at and ctx.now - m.clicked_at > GIVE_UP_MS then
            task.once = true
            return "fail", "the essence does not open after " .. clicks .. " clicks"
        end
        if task.state.pause and ctx.now < task.state.pause then return "running", "opening essence (" .. clicks .. " clicks)" end
        task.state.orb_sends = task.state.orb_sends or 0
        if mc.corrupt and m and not m.corrupted and not task.state.orb_done and task.state.orb_sends < MAX_ORB_SENDS then
            local st, note = corrupt_step(e, m, task, ctx)
            if st then return st, note end
        end
        local res, why = ctx.act.interact(ctx, e, task.key, { force = true, retry_ms = 1100, close_after = CLOSE_AFTER })
        if res == "sent" or res == "waiting" then ctx.bot.encounter_pause(ctx.now, 1100) end
        if res == "fail" then
            if clicks == 0 or Tasks.path_blocked(why) then
                task.max_fails = FIRST_TRIES
                return "fail", why
            end
            task.state.pause = ctx.now + RETRY_PAUSE_MS
        elseif res == "sent" then
            Crystals.clicked(task.entity_id, ctx.now)
            task.state.pause = ctx.now + 900
            clicks += 1
        end
        return "running", "opening essence (" .. clicks .. " clicks)"
    end,
    settings = function(mc, W)
        W.toggle(mc, "corrupt", "Corrupt essences", "Uses a Vaal Orb on the essence before opening it, whenever one is in the inventory")
        if mc.corrupt then
            W.number(mc, "keep", "Minimum Vaal Orbs to restock", { min = 0, max = 100, unit = "Vaal Orbs" })
        end
    end,
})
