local Move = require("bot.move")
local Tasks = require("bot.tasks")

local Pickup = {}

local SCAN_MS = 400
local MAX_SENDS = 6
local NEAR_CELLS = 40
local HOLD_SCORE = 1e13
local SPOT_MS = 3000
local SPOT_CELLS = 20
local CALM_CELLS = 40
local CALM_MS = 20000

local function busy_fight(st, limit, now)
    local n = core.combat.count_enemies(core.object_manager.get_local_player(), CALM_CELLS, { los = true }) or 0
    if n < limit then
        st.busy_since = nil
        return false
    end
    st.busy_since = st.busy_since or now
    return now - st.busy_since < CALM_MS
end

local function stand_at(st, id, t, now)
    local s = st.spots[id]
    if not s or now - s.at > SPOT_MS then
        local c = Move.spot(t.x, t.y, SPOT_CELLS)
        s = { at = now, x = c and c.x or t.x, y = c and c.y or t.y }
        st.spots[id] = s
    end
    return { x = s.x, y = s.y }
end

function Pickup.module(spec)
    local M = {
        id = spec.id, name = spec.name, icon = spec.icon, scope = "map", text = spec.text,
        default_on = spec.default_on, defaults = spec.defaults or { enabled = spec.default_on ~= false },
        priorities = { { key = spec.priority, label = spec.priority_label or spec.name, default = spec.priority_default or 1.0 } },
        settings = spec.settings,
    }
    local st = { list = {}, at = -math.huge, used = {}, memory = {}, near = {}, spots = {} }

    function M.on_area()
        st = { list = {}, at = -math.huge, used = {}, memory = {}, near = {}, spots = {} }
        if spec.on_area then spec.on_area() end
    end

    function M.targets()
        return st.list
    end

    function M.remembered()
        local n = 0
        for id in pairs(st.memory) do
            if not st.used[id] then n += 1 end
        end
        return n
    end

    function M.propose(ctx, out)
        local mc = ctx.mcfg(M.id)
        if ctx.now - st.at >= (spec.scan_ms or SCAN_MS) then
            st.at = ctx.now
            local ok, list = pcall(spec.scan, ctx, mc)
            st.list = ok and type(list) == "table" and list or {}
            st.busy = spec.calm ~= nil and next(st.memory) ~= nil and busy_fight(st, spec.calm, ctx.now)
            if not ok then ctx.log_once("scan " .. M.id, "Bot: " .. M.id .. " scan failed: " .. tostring(list)) end
            if spec.remember == false then st.memory = {} end
            local seen = {}
            for _, t in ipairs(st.list) do
                if t.id then
                    seen[t.id] = true
                    st.memory[t.id] = t
                end
            end
            for id, t in pairs(st.memory) do
                if not seen[id] and Move.dist(ctx.pos, t) < 25 then st.used[id] = true end
            end
        end
        if st.busy then return end
        for id, t in pairs(st.memory) do
            if not st.used[id] then
                local far = Move.dist(ctx.pos, t)
                local key = M.id .. ":" .. id
                if far < NEAR_CELLS and Tasks.waiting[key] and not st.near[id] then
                    st.near[id] = true
                    Tasks.waiting[key] = nil
                end
                out[#out + 1] = {
                    key = key, kind = M.id, retry_path = true, label = (t.label or M.name) .. (far > 80 and " (remembered)" or ""), entity_id = id,
                    cell = stand_at(st, id, t, ctx.now), data = t, interrupt = t.hold or t.interrupt and far <= 40, collect = spec.remember ~= false,
                    score = t.hold and HOLD_SCORE or ctx.score(t.base or 100, ctx.priority(spec.priority), far),
                }
            end
        end
    end

    function M.run(task, ctx)
        local e = core.object_manager.get_entity(task.entity_id)
        if not e then
            if spec.remember ~= false and task.data and Move.dist(ctx.pos, task.data) > 20 then
                local res, why = Move.to(ctx, task.data, task.key .. ":back", { near = 12 })
                if res == "fail" then
                    if not Tasks.path_blocked(why) then st.used[task.entity_id] = true end
                    return "fail", why
                end
                return "running", "walking back to " .. tostring(task.data.label or M.name)
            end
            if spec.unfinished and spec.unfinished(task, ctx) then return "running", "waiting for it to show up again" end
            st.used[task.entity_id] = true
            return "done", "gone"
        end
        if spec.finished and spec.finished(e, task, ctx) then
            st.used[task.entity_id] = true
            return "done", spec.done_text or "done"
        end
        if spec.run then return spec.run(e, task, ctx, st) end
        task.state.sends = task.state.sends or 0
        local res, why = ctx.act.interact(ctx, e, task.key, { range = spec.range, force = task.data and task.data.force })
        if res == "sent" then
            task.state.sends = task.state.sends + 1
            if task.state.sends >= (spec.max_sends or MAX_SENDS) then
                st.used[task.entity_id] = true
                if spec.finish_after_send then return "done", "used" end
                return "fail", "no reaction"
            end
        end
        if res == "fail" then return "fail", why end
        return "running", res
    end

    return M
end

function Pickup.entity_row(e, label, base, extra)
    local p = e:get_position()
    if not p then return nil end
    local t = { id = e:get_id(), x = p.x, y = p.y, label = label, base = base }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end

return Pickup
