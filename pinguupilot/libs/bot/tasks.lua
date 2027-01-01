local Trace = require("bot.trace")
local Tasks = {}

local SWITCH_MARGIN = 1.3
local function no_costs()
    return { at = -math.huge, pos = nil, map = {}, job = nil }
end
local costs = no_costs()
local plans = {}
local FAILS_TO_BLACKLIST = 2
local PATH_TRIES = 8
local PATH_WAIT_MS = 10000
local PATH_WAIT_MAX_MS = 60000

Tasks.waiting = {}
Tasks.path_fails = {}
Tasks.current = nil
Tasks.proposals = {}
Tasks.done = {}
Tasks.failed = {}
Tasks.blacklist = {}
Tasks.no_way = {}
Tasks.note = nil

function Tasks.reset()
    Tasks.reset_costs()
    Tasks.current = nil
    Tasks.proposals = {}
    Tasks.done = {}
    Tasks.failed = {}
    Tasks.blacklist = {}
    Tasks.no_way = {}
    Tasks.waiting = {}
    Tasks.path_fails = {}
    Tasks.note = nil
    Tasks.forget_returns()
end

function Tasks.path_blocked(note)
    local text = tostring(note)
    return text:find("no_way", 1, true) ~= nil or text:find("no path", 1, true) ~= nil or text:find("path search timed out", 1, true) ~= nil
end

function Tasks.score(base, priority, distance)
    return base * (priority or 1)
end

local COST_REFRESH_MS = 1000
local COST_MOVED_MS = 400
local COST_BATCH = 32
local COST_CELLS = 10000
local BLOCKED_KEEP_MS = 5000
local FAR_KEEP_MS = 10000
local JOB_LIMIT_MS = 5000
local function straight(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

function Tasks.reset_costs()
    if costs.job then pcall(costs.job.handle.cancel, costs.job.handle) end
    costs = no_costs()
    plans = {}
end

local function whole(cell)
    return { x = math.floor(cell.x + 0.5), y = math.floor(cell.y + 0.5) }
end

local function poll_far(now)
    local job = costs.job
    if not job then return end
    local ok, path, why = pcall(job.handle.poll, job.handle)
    if ok and path == nil and why == "pending" and now - job.at < JOB_LIMIT_MS then return end
    costs.job = nil
    local entry = { at = now, far = true, straight = job.straight }
    if ok and type(path) == "table" and #path > 0 then
        local length, last = 0, job.from
        for _, p in ipairs(path) do
            length += straight(last, p)
            last = p
        end
        entry.cost = length
    elseif why == "no_path" or why == "goal_not_walkable" then
        entry.blocked = true
    else
        pcall(job.handle.cancel, job.handle)
    end
    costs.map[job.key] = entry
end

local function start_far(with, ctx)
    if costs.job then return end
    for _, t in ipairs(with) do
        local e = costs.map[t.key]
        if e and e.wait then
            local from = whole(ctx.pos)
            local ok, handle = pcall(core.nav.find_path_job, from, whole(t.cell))
            if ok and handle then
                costs.job = { handle = handle, key = t.key, at = ctx.now, straight = t.straight, from = from }
            else
                e.wait, e.at = nil, ctx.now
            end
            return
        end
    end
end

local function refresh_costs(with, ctx)
    table.sort(with, function(a, b) return a.straight < b.straight end)
    local cells, tasks = {}, {}
    for i = 1, math.min(COST_BATCH, #with) do
        local e = costs.map[with[i].key]
        local keep = e and (e.wait or e.far and ctx.now - e.at <= FAR_KEEP_MS or e.blocked and ctx.now - e.at <= BLOCKED_KEEP_MS)
        if not keep then
            cells[#cells + 1] = whole(with[i].cell)
            tasks[#tasks + 1] = with[i]
        end
    end
    costs.at, costs.pos = ctx.now, { x = ctx.pos.x, y = ctx.pos.y }
    if #cells == 0 then return end
    local ok, rows = pcall(core.nav.get_path_costs, cells, { links = false, max_cost = 3000, max_expanded = COST_CELLS })
    if not ok or type(rows) ~= "table" then return end
    local old = costs.map
    costs.map = {}
    for _, t in ipairs(with) do costs.map[t.key] = old[t.key] end
    for i, r in ipairs(rows) do
        local t = tasks[i]
        if r.cost then
            costs.map[t.key] = { cost = r.cost, straight = t.straight, at = ctx.now }
        elseif r.reason == "no_path" or r.reason == "goal_not_walkable" then
            costs.map[t.key] = { blocked = true, at = ctx.now }
        elseif r.reason == "over_budget" then
            local e = costs.map[t.key] or {}
            e.far, e.wait = true, true
            costs.map[t.key] = e
        else
            costs.map[t.key] = nil
        end
    end
end

local function apply_distance(list, ctx)
    local with = {}
    for _, t in ipairs(list) do
        t.path = nil
        if t.marked_unreachable then t.unreachable, t.marked_unreachable = nil, nil end
        if t.cell and t.cell.x and t.cell.y then
            t.straight = straight(ctx.pos, t.cell)
            with[#with + 1] = t
        end
    end
    if #with == 0 then return end
    poll_far(ctx.now)
    local moved = not costs.pos or straight(costs.pos, ctx.pos) > 8
    local age = ctx.now - costs.at
    if age > COST_REFRESH_MS or moved and age > COST_MOVED_MS then refresh_costs(with, ctx) end
    start_far(with, ctx)
    for _, t in ipairs(with) do
        local c = costs.map[t.key]
        local d
        if c and c.blocked then
            d = t.straight * 3 + 50
            t.unreachable, t.marked_unreachable = true, true
        elseif c and c.cost then
            d = math.max(t.straight, c.cost + t.straight - c.straight)
        else
            d = t.straight * 1.3
        end
        t.path = d
        local f = (30 / (d + 10)) ^ 1.5
        if t.entity_id and t.kind ~= "fight" and t.kind ~= "hunt" and t.kind ~= "loot" and d <= 8 then f = f * 20 end
        t.score = (t.score or 0) * f
    end
end

function Tasks.is_done(key)
    return Tasks.done[key] == true
end

function Tasks.block(key)
    if key then Tasks.blacklist[key] = true end
end

local PLAN_MS = 120
local PLAN_CURRENT_MS = 60
local PLAN_AT_LEAST = 4
local PLAN_BUDGET_S = 0.002
local REFRESH_MS = 60

function Tasks.refresh(m)
    local p = plans[m]
    if p then p.at = math.min(p.at, core.get_update_time() - PLAN_MS + REFRESH_MS) end
end

local function plan(m, ctx)
    local out = {}
    Trace.log("propose " .. tostring(m.id))
    local ok, err = pcall(m.propose, ctx, out)
    if not ok then
        ctx.log_once("propose " .. m.id, "Bot: " .. m.id .. " failed: " .. tostring(err))
        out = {}
    end
    for _, t in ipairs(out) do
        t.module = m
        t.worth = t.score
    end
    plans[m] = { at = ctx.now, out = out }
end

local function plan_due(modules, ctx)
    local due = {}
    local current = Tasks.current and Tasks.current.module
    for _, m in ipairs(modules) do
        if m.propose then
            local p = plans[m]
            if not ctx.allows(m) then
                plans[m] = nil
            elseif not p or m == current and ctx.now - p.at >= PLAN_CURRENT_MS then
                plan(m, ctx)
            elseif ctx.now - p.at >= PLAN_MS then
                due[#due + 1] = m
            end
        end
    end
    table.sort(due, function(a, b) return plans[a].at < plans[b].at end)
    local started = os.clock()
    for i, m in ipairs(due) do
        if i > PLAN_AT_LEAST and os.clock() - started > PLAN_BUDGET_S then return end
        plan(m, ctx)
    end
end

local function usable(task)
    return task and task.key and not Tasks.done[task.key] and not Tasks.blacklist[task.key] and (task.score or 0) > 0
        and (Tasks.waiting[task.key] == nil or core.get_update_time() >= Tasks.waiting[task.key])
end

function Tasks.collect(modules, ctx)
    local list = {}
    plan_due(modules, ctx)
    for _, m in ipairs(modules) do
        local p = plans[m]
        for _, t in ipairs(p and p.out or {}) do
            t.score = t.worth
            if usable(t) then list[#list + 1] = t end
        end
    end
    pcall(apply_distance, list, ctx)
    table.sort(list, function(a, b) return a.score > b.score end)
    Tasks.proposals = list
    return list
end

local function find(list, key)
    for _, t in ipairs(list) do
        if t.key == key then return t end
    end
    return nil
end

local function take(task, now)
    if task then task.state, task.chosen_at, task.way_until = nil, now, nil end
    Tasks.current = task
    return task
end

local MIN_HOLD_MS = 4000
local YIELDS = { cleanup = true, monster = true, chest = true, scout = true, prepare = true, standalone = true }

local WAY_NEAR, WAY_EXTRA, WAY_MIN = 120, 60, 60
local WAY_HOLD_MS = 20000
local WAY_KINDS = { loot = true, altar = true, breach = true, chests = true, shrines = true, strongbox = true, essence = true, monoliths = true }

local RETURN_MS = 60000
local STAY_MS, STAY_MAX_MS = 15000, 60000
local STAY_FACTOR = 4
local STAY_FAR = 60
local LAP_MS, LAPS_MAX = 20000, 3
local LAP_HOLD_MS, LAP_HOLD_MAX_MS = 20000, 60000
local left = {}
local laps = {}

function Tasks.forget_returns()
    left, laps = {}, {}
end

local function note_lap(cur, best, now)
    if cur.label == "Kill mob (nearby)" or best.label == "Kill mob (nearby)" then return end
    local from = laps[cur.key] or { n = 0, holds = 0 }
    from.at = now
    laps[cur.key] = from
    local back = laps[best.key]
    if not back then return end
    back.n = now - back.at < LAP_MS and back.n + 1 or 0
    if back.n < LAPS_MAX then return end
    back.n = 0
    back.hold = now + math.min(LAP_HOLD_MAX_MS, LAP_HOLD_MS * 2 ^ back.holds)
    back.holds += 1
    core.log("Bot: going back and forth, finishing this first: " .. tostring(best.label))
end

local function holding(cur, best, now)
    if best.label == "Kill mob (nearby)" then return false end
    local l = laps[cur.key]
    return l ~= nil and l.hold ~= nil and now < l.hold
end

local function staying(cur, best, now)
    local l = left[cur.key]
    return l ~= nil and l.stay_until ~= nil and now < l.stay_until and (cur.straight or 0) > STAY_FAR and best.score < cur.score * STAY_FACTOR
end

local function switch(cur, best, now)
    if (cur.straight or 0) > STAY_FAR and (best.straight or 0) > STAY_FAR then
        local old = left[cur.key]
        left[cur.key] = { at = now, times = old and now - old.at < RETURN_MS and old.times or 0 }
        local back = left[best.key]
        if back and now - back.at < RETURN_MS then
            back.times += 1
            back.stay_until = now + math.min(STAY_MAX_MS, STAY_MS * 2 ^ (back.times - 1))
        end
    end
    note_lap(cur, best, now)
    return take(best, now)
end

local function within_reach(t)
    return t.collect and WAY_KINDS[t.kind] and not t.idle and not t.unreachable and t.cell and (t.path or math.huge) <= WAY_NEAR
end

local function on_way(goal, list)
    if not goal or goal.interrupt or goal.grab or goal.idle or not goal.cell or (goal.path or 0) <= WAY_MIN then return goal end
    if goal.module and goal.module.id == "expedition" then return goal end
    local pick, least = goal, WAY_EXTRA
    for _, t in ipairs(list) do
        if t.key ~= goal.key and within_reach(t) then
            local extra = t.path + straight(t.cell, goal.cell) - goal.straight
            if extra < least then pick, least = t, extra end
        end
    end
    return pick
end

local function set_off(goal, list, now)
    local pick = on_way(goal, list)
    take(pick, now)
    if pick ~= goal then pick.way_until = now + WAY_HOLD_MS end
    return pick
end

local function close_by(cur, best)
    return within_reach(best) and (cur.path or 0) > math.max(WAY_MIN, best.path * 2)
end

function Tasks.choose(list)
    local now = core.get_update_time()
    local cur = Tasks.current
    local best = list[1]
    if best and not best.grab and best.module and best.module.id == "expedition" and YIELDS[best.kind] then
        for _, t in ipairs(list) do
            if t.grab then
                best = t
                break
            end
        end
    end
    if cur then
        local fresh = find(list, cur.key)
        if not fresh then
            if not best then return take(nil, now) end
            switch(cur, best, now)
            return set_off(best, list, now)
        end
        if fresh ~= cur then
            for k, v in pairs(fresh) do
                if k ~= "state" and k ~= "chosen_at" then cur[k] = v end
            end
            cur.unreachable = fresh.unreachable
        end
        local on_detour = cur.way_until ~= nil and now < cur.way_until and not cur.unreachable
        local held = on_detour or not cur.idle and now - (cur.chosen_at or 0) < MIN_HOLD_MS and not (best and close_by(cur, best))
        if best and best.key ~= cur.key and ((best.grab and not cur.grab) or (best.interrupt and not cur.interrupt and not holding(cur, best, now)) or (not held and not holding(cur, best, now) and best.score > cur.score * SWITCH_MARGIN and not staying(cur, best, now))) then
            switch(cur, best, now)
            return set_off(best, list, now)
        end
        if on_detour or holding(cur, cur, now) then return cur end
        local pick = on_way(cur, list)
        if pick ~= cur then
            switch(cur, pick, now)
            pick.way_until = now + WAY_HOLD_MS
        end
        return Tasks.current
    end
    return set_off(best, list, now)
end

function Tasks.finish(task, status, note)
    if not task then return end
    if task.module then plans[task.module] = nil end
    if status == "done" then
        if not task.repeatable then Tasks.done[task.key] = true end
        if task.module and task.module.id == "doors" then Tasks.reopen() end
    elseif status == "fail" then
        if tostring(note):find("no_way", 1, true) then Tasks.no_way[task.key] = true end
        local counts, limit = Tasks.failed, task.max_fails or FAILS_TO_BLACKLIST
        if task.retry_path and Tasks.path_blocked(note) then counts, limit = Tasks.path_fails, PATH_TRIES end
        local n = (counts[task.key] or 0) + 1
        counts[task.key] = n
        if counts == Tasks.path_fails then
            Tasks.waiting[task.key] = core.get_update_time() + math.min(PATH_WAIT_MS * 2 ^ (n - 1), PATH_WAIT_MAX_MS)
        end
        if n >= limit or task.once then Tasks.blacklist[task.key] = true end
        if Tasks.on_fail then pcall(Tasks.on_fail, task, note, n >= limit or task.once) end
    end
    Tasks.note = note and (task.label .. ": " .. note) or nil
    if Tasks.current == task then Tasks.current = nil end
end

function Tasks.reopen()
    for key in pairs(Tasks.no_way) do
        Tasks.blacklist[key] = nil
        Tasks.failed[key] = nil
    end
    Tasks.no_way = {}
end

function Tasks.run(task, ctx)
    if not task then return nil end
    task.state = task.state or {}
    Trace.log("run " .. tostring(task.module and task.module.id) .. " " .. tostring(task.kind))
    local ok, status, note = pcall(task.module.run, task, ctx)
    if not ok then
        ctx.log_once("run " .. task.module.id, "Bot: " .. task.module.id .. " error: " .. tostring(status))
        Tasks.finish(task, "fail", "error")
        return "fail"
    end
    if status == "done" or status == "fail" then Tasks.finish(task, status, note) end
    return status, note
end

return Tasks
