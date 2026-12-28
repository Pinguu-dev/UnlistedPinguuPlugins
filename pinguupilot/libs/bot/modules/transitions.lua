local Pickup = require("bot.pickup")
local Move = require("bot.move")

local KNOWN_RADIUS = 25
local QUIET_MS = 15000

local known = { spots = {}, last = -math.huge }
local logged_arena = {}

local function near_known(p)
    for _, k in ipairs(known.spots) do
        local dx, dy = p.x - k.x, p.y - k.y
        if dx * dx + dy * dy <= KNOWN_RADIUS * KNOWN_RADIUS then return true end
    end
    return false
end

local function remember(p)
    if p and p.x then known.spots[#known.spots + 1] = { x = p.x, y = p.y } end
end

local function local_transition(e, area_id)
    local ok, t = pcall(e.get_area_transition, e)
    if not ok or not t then return nil end
    if t.disabled or t.ready == false then return nil end
    if t["local"] or t.kind == "teleport" or t.kind == "local" or t.area == area_id then return t end
    return nil
end

local function way_out(path)
    return path:find("BossElevatorTransitionUp", 1, true) ~= nil or path:find("ArenaExit", 1, true) ~= nil
end

local M = Pickup.module({
    remember = false,
    id = "transitions",
    name = "Stairs & Transitions",
    icon = "log-in",
    text = "Takes stairs, telepads and other crossings inside the map once, so the path search learns where they lead. Afterwards the bot uses them only when its way goes through them.",
    priority = "transitions", priority_label = "Stairs & Transitions", priority_default = 1.0,
    defaults = { enabled = true, radius = 60 },
    scan = function(ctx, mc)
        local out = {}
        local quiet = ctx.now - known.last < QUIET_MS
        local clear = ctx.bot.by_id.clear
        local floor_open = clear and clear.floor_open()
        local boss_alive = clear and clear.boss_state and clear.boss_state() ~= "dead"
        if boss_alive and clear.boss_spot then
            local spot = clear.boss_spot()
            if spot then
                local okR, r = pcall(core.nav.is_reachable, { x = spot.x, y = spot.y }, 25)
                if okR and r == true then boss_alive = false end
            end
        end
        local area_id = ctx.area:get_id()
        for _, e in ipairs(core.object_manager.get_entities(floor_open == false and { kind = "transition" } or { max_distance = math.max(mc.radius or 120, 150) }) or {}) do
            local kind = e:get_kind()
            if kind ~= "monster" and kind ~= "item" and kind ~= "chest" and kind ~= "player" and kind ~= "npc" then
                local path = tostring(e:get_path() or "")
                local okA, raw = pcall(e.get_area_transition, e)
                local name = tostring(e:get_name() or (okA and raw and raw.label) or "")
                local arena = (name:lower():find("arena", 1, true) or path:lower():find("arena", 1, true)) and boss_alive
                local t = local_transition(e, area_id)
                local p = e:get_position()
                if okA and raw and arena and not t and not logged_arena[path] then
                    logged_arena[path] = true
                    core.log("Bot: arena transition is not local: " .. path .. " kind=" .. tostring(raw.kind) .. " area=" .. tostring(raw.area) .. " ready=" .. tostring(raw.ready))
                end
                local sub = t and tostring(t.area or "")
                if sub and sub:find("ExpeditionSubArea_", 1, true) == 1 and not sub:find("Boss", 1, true) then
                    local ex = ctx.bot.by_id.expedition
                    if ex and (not ex.sublevels(ctx) or ex.holding()) then t = nil end
                end
                if arena and t and p and not Move.spot(p.x, p.y, 20) then t = nil end
                if t and p and not Move.crossing_blocked(p, ctx.now) and (arena or (not quiet and not floor_open and not t.lands and not near_known(p))) and not way_out(path) then
                    local row = Pickup.entity_row(e, "Take " .. (name ~= "" and name or "Stairs"), arena and 300 or 120)
                    if row and arena then row.interrupt = true end
                    out[#out + 1] = row
                end
            end
        end
        return out
    end,
    finished = function(e, task, ctx)
        local t = local_transition(e, ctx.area:get_id())
        if t == nil or t.lands ~= nil then
            remember(e:get_position())
            if t and t.lands then remember(t.lands) end
            return true
        end
        return false
    end,
    on_area = function()
        known = { spots = {}, last = -math.huge }
    end,
    finish_after_send = true,
    max_sends = 4,
    run = function(e, task, ctx, st)
        local p = e:get_position()
        if p and Move.crossing_blocked(p,ctx.now) then return "done", "recent crossing; rerouting" end
        task.state.sends = task.state.sends or 0
        local res, why = ctx.act.interact(ctx,e,task.key,{force=task.data and task.data.force})
        if res == "sent" then
            Move.note_crossing(p,ctx.now)
            task.state.sends += 1
            if task.state.sends >= 4 then st.used[task.entity_id]=true; return "done", "used" end
        end
        if res == "fail" then return "fail",why end
        return "running",res
    end,
    settings = function(mc, W)
        W.number(mc, "radius", "Search radius", { min = 20, max = 300, unit = "cells" })
    end,
})

function M.taken(p)
    return near_known(p)
end

function M.unused(e, area_id)
    local t = local_transition(e, area_id)
    local p = t and not t.lands and e:get_position()
    if not p or near_known(p) then return false end
    return not way_out(tostring(e:get_path() or ""))
end

function M.on_teleport(at)
    if not at then return end
    remember(at.from)
    remember(at.to)
    known.last = core.get_update_time()
end

return M
