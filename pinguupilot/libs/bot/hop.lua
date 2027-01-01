local Move = require("bot.move")
local Act = require("bot.act")
local Tasks = require("bot.tasks")

local H = { speed = 80, cost_s = 4 }

local SCAN_MS = 500
local SAME, LANDED, AT_HAND = 15, 40, 20
local FAR = 250
local GAIN_S = 3
local JOB_MS, KEEP_NO_MS = 8000, 8000
local GOAL_SHIFT, POS_SHIFT = 40, 80
local WALK_MS, CLICK_MS, NODE_MS, FIGHT_MS = 40000, 10000, 4000, 8000
local SEND_GAP_MS, SENDS = 1200, 3
local PAUSE_MS, FAIL_PAUSE_MS = 10000, 60000
local FAILS = 2
local NO_WAY = 5000
local BLOCKED = { no_path = true, no_way = true }

local active, plan = nil, nil
local sample = nil

local function dist(a, b)
    return Move.dist(a, b)
end

local function state_of(e)
    local ok, s = pcall(e.get_state_machine, e)
    return ok and type(s) == "table" and tonumber(s.checkpoint_state) or 0
end

local function memory(ctx)
    local map = ctx.bot.map
    if not map then return nil end
    map.checkpoints = map.checkpoints or {}
    local id = ctx.area:get_id()
    map.checkpoints[id] = map.checkpoints[id] or { list = {}, at = -math.huge, rest = -math.huge, fails = 0 }
    return map.checkpoints[id]
end

local function known_at(mem, p)
    for _, c in ipairs(mem.list) do
        if dist(c, p) <= SAME then return c end
    end
    return nil
end

local function ground(p)
    return core.nav.find_walkable_cell(math.floor(p.x), math.floor(p.y), SAME) or p
end

local function scan(ctx, mem)
    if ctx.now - mem.at < SCAN_MS then return end
    mem.at = ctx.now
    for _, e in ipairs(core.object_manager.get_entities({ has_type = "checkpoint" }) or {}) do
        local p = e:get_position()
        if p and state_of(e) >= 1 and not known_at(mem, p) then
            mem.list[#mem.list + 1] = { x = p.x, y = p.y, stand = ground({ x = p.x, y = p.y }) }
        end
    end
end

local function clock_speed(ctx)
    local status = tostring(Move.status)
    if not (status:find("^moving") or status:find("^travelling") or status:find("^sprinting")) then
        sample = nil
        return
    end
    if not sample then
        sample = { x = ctx.pos.x, y = ctx.pos.y, at = ctx.now }
        return
    end
    local s = (ctx.now - sample.at) / 1000
    if s < 1 then return end
    local v = dist(ctx.pos, sample) / s
    sample = { x = ctx.pos.x, y = ctx.pos.y, at = ctx.now }
    if v > 20 and v < 250 then H.speed = math.clamp(H.speed + (v - H.speed) * 0.1, 50, 140) end
end

local function drop_plan()
    if plan and plan.job then pcall(plan.job.cancel, plan.job) end
    plan = nil
end

function H.reset()
    drop_plan()
    active, sample = nil, nil
end

local function saved(direct, around)
    return (direct - around) / H.speed - H.cost_s
end

local function pair(mem, pos, goal)
    local a, ad, b, bd = nil, math.huge, nil, math.huge
    for _, c in ipairs(mem.list) do
        local d, g = dist(c, pos), dist(c, goal)
        if d < ad then a, ad = c, d end
        if not c.missing and g < bd then b, bd = c, g end
    end
    if not a or not b or a == b then return nil end
    return a, b, ad + bd
end

local function length(way)
    local n = 0
    for _, leg in ipairs(way.legs or { { path = way } }) do
        local last = nil
        for _, p in ipairs(leg.path or {}) do
            if last then n += dist(last, p) end
            last = p
        end
    end
    return n
end

local function whole(p)
    return { x = math.floor(p.x + 0.5), y = math.floor(p.y + 0.5) }
end

local function measure(now, from, to)
    if not plan.job then
        local job, why = core.nav.find_way_job(whole(from), whole(to), {})
        if job then plan.job, plan.job_at = job, now return nil end
        if tostring(why):find("loading", 1, true) or why == "busy" then return nil end
        return NO_WAY, not BLOCKED[why]
    end
    local way, why = plan.job:poll()
    if type(way) == "table" then
        plan.job = nil
        return length(way)
    end
    if why == "pending" or why == "busy" then
        if now - plan.job_at < JOB_MS then return nil end
        pcall(plan.job.cancel, plan.job)
        plan.job = nil
        return NO_WAY, true
    end
    plan.job = nil
    return NO_WAY, not BLOCKED[why]
end

local function refuse(now)
    if plan.job then pcall(plan.job.cancel, plan.job) end
    plan.job, plan.no = nil, now
end

local function consider(ctx, mem, task)
    local goal = task.cell
    if (task.path or dist(ctx.pos, goal)) < FAR then return drop_plan() end
    local a, b, least = pair(mem, ctx.pos, goal)
    if not a then return drop_plan() end
    local same = plan and plan.a == a and plan.b == b and dist(plan.goal, goal) <= GOAL_SHIFT and dist(plan.pos, ctx.pos) <= POS_SHIFT
    if same and plan.no then
        if ctx.now - plan.no < KEEP_NO_MS then return end
        same = false
    end
    if not same then
        drop_plan()
        if saved(task.unreachable and NO_WAY or math.max(task.path or 0, dist(ctx.pos, goal) * 1.5), least) < GAIN_S then return end
        plan = { a = a, b = b, goal = { x = goal.x, y = goal.y }, spot = ground(goal), pos = { x = ctx.pos.x, y = ctx.pos.y } }
    end
    if not plan.direct then
        local n, unsure = measure(ctx.now, plan.pos, plan.spot)
        if not n then return end
        plan.direct = n
        if unsure or saved(n, least) < GAIN_S then return refuse(ctx.now) end
        return
    end
    if not plan.rest then
        local n = measure(ctx.now, b.stand, plan.spot)
        if not n then return end
        plan.rest = n
        if n >= NO_WAY or saved(plan.direct, n + dist(ctx.pos, a)) < GAIN_S then return refuse(ctx.now) end
        return
    end
    local n = measure(ctx.now, ctx.pos, a.stand)
    if not n then return end
    local gain = saved(plan.direct, n + plan.rest)
    if n >= NO_WAY or gain < GAIN_S then return refuse(ctx.now) end
    active = {
        a = a, b = b, goal = plan.goal, key = task.key, map = ctx.bot.map, since = ctx.now, seen = ctx.now, sends = 0,
        gain = plan.direct < NO_WAY and gain or nil,
    }
    core.log(string.format("Bot: taking the checkpoint at %.0f,%.0f to %.0f,%.0f for %s: on foot %s, this way %.0f cells (%.0f cells/s, %.1f s for the jump)",
        a.x, a.y, b.x, b.y, tostring(task.label), plan.direct < NO_WAY and string.format("%.0f cells", plan.direct) or "no way", n + plan.rest, H.speed, H.cost_s))
    drop_plan()
end

local function give_up(ctx, mem, why)
    core.log("Bot: the checkpoint did not work, walking: " .. why)
    if active.clicked then Act.close_panels(ctx.now) end
    active = nil
    mem.fails += 1
    mem.rest = mem.fails >= FAILS and math.huge or ctx.now + FAIL_PAUSE_MS
    ctx.bot.wall_panel_until = nil
    return nil
end

local function landed(ctx, mem)
    if active.near_at then H.cost_s = math.clamp((H.cost_s + (ctx.now - active.near_at) / 1000) / 2, 2, 10) end
    ctx.event("took a checkpoint" .. (active.gain and string.format(", about %.0f s faster", active.gain) or ", there was no other way"))
    active = nil
    mem.rest, mem.fails = ctx.now + PAUSE_MS, 0
    ctx.bot.wall_panel_until = nil
    Move.reset()
    Tasks.reset_costs()
    if Tasks.current then Tasks.current.chosen_at = ctx.now end
    return nil
end

local function node_of(b)
    for _, c in ipairs(core.checkpoints.get() or {}) do
        if dist(c, b) <= SAME then return c end
    end
    return nil
end

local function choose_node(ctx, mem)
    local h = active
    ctx.bot.wall_panel_until = ctx.now + 3000
    ctx.bot.hold_combat_until = ctx.now + 400
    h.panel_at = h.panel_at or ctx.now
    local node = node_of(h.b)
    if not node then
        if ctx.now - h.panel_at < NODE_MS then return "waiting for the list" end
        h.b.missing = true
        return give_up(ctx, mem, "it is not in the list")
    end
    if not h.sent or ctx.now - h.sent >= SEND_GAP_MS then
        if h.sends >= SENDS then return give_up(ctx, mem, "the game does not take me there") end
        local r, why = core.checkpoints.travel(node, { require_panel = true })
        h.sent, h.sends = ctx.now, h.sends + 1
        if not r then core.log("Bot: checkpoint travel refused: " .. tostring(why)) end
    end
    return "travelling"
end

local function entity_at(p)
    for _, e in ipairs(core.object_manager.get_entities({ has_type = "checkpoint", max_distance = 150 }) or {}) do
        local at = e:get_position()
        if at and dist(at, p) <= SAME and e:is_targetable() == true and state_of(e) >= 1 then return e end
    end
    return nil
end

local function drive(ctx, mem, task, enemies)
    local h = active
    if h.map ~= ctx.bot.map or ctx.now - h.seen > 5000 then active = nil return nil end
    h.seen = ctx.now
    if h.sent and dist(ctx.pos, h.b) <= LANDED then return landed(ctx, mem) end
    if core.checkpoints.is_panel_open() == true and h.clicked then return choose_node(ctx, mem) end
    if h.clicked then
        if ctx.now - (h.sent or h.clicked) > CLICK_MS then return give_up(ctx, mem, h.sent and "I am still here" or "the list does not open") end
        if h.sent then return "travelling" end
    elseif task.interrupt or task.grab or task.key ~= h.key and dist(task.cell or ctx.pos, h.goal) > POS_SHIFT then
        active = nil
        return nil
    elseif ctx.now - h.since > WALK_MS then
        return give_up(ctx, mem, "I cannot get to it")
    end
    local near = dist(ctx.pos, h.a) <= AT_HAND
    if near then
        h.near_at = h.near_at or ctx.now
        if not h.clicked and enemies(AT_HAND * 2) > 0 then
            h.fight_at = h.fight_at or ctx.now
            if ctx.now - h.fight_at < FIGHT_MS then
                h.near_at = nil
                return "killing the monsters next to it"
            end
            active = nil
            mem.rest = ctx.now + PAUSE_MS
            return nil
        end
    end
    local e = entity_at(h.a)
    if not e then
        if near then return give_up(ctx, mem, "it is gone") end
        if Move.to(ctx, h.a.stand, "hop", { near = AT_HAND / 2 }) == "fail" then return give_up(ctx, mem, "no way to it") end
        return "walking to it"
    end
    local res, why = Act.interact(ctx, e, "hop:" .. e:get_id(), { retry_ms = 2500 })
    if res == "fail" then return give_up(ctx, mem, tostring(why)) end
    if res == "sent" then
        h.clicked = h.clicked or ctx.now
        ctx.bot.wall_panel_until = ctx.now + 3000
    end
    return h.clicked and "opening the list" or "walking to it"
end

function H.watch(ctx)
    local mem = memory(ctx)
    if not mem then return end
    scan(ctx, mem)
    clock_speed(ctx)
end

function H.run(ctx, task, enemies)
    local mem = memory(ctx)
    if not mem then return nil end
    local note = nil
    if active then
        note = drive(ctx, mem, task, enemies)
    elseif ctx.cfg.evade.checkpoint_travel == false or ctx.now < mem.rest or #mem.list < 2 or not task.cell or task.interrupt or task.grab or task.idle then
        drop_plan()
    else
        consider(ctx, mem, task)
    end
    return note and "Checkpoint: " .. note .. ", then " .. tostring(task.label) or nil
end

return H
