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
Tasks.deferred = {}
local family_wait = {}
local activity = {}
local active_key = nil
local DEFER_MS = 30000
local INACTIVE_MS = 15000
local optional = {
    vaal=true, essence=true, ritual=true, chests=true, strongbox=true, breakables=true,
    monoliths=true, shrines=true, specials=true, abyss=true, breach=true,
    expedition=true, remnants=true, exiles=true, delirium=true, wildwood=true,
    checkpoints=true, doors=true, clear=true, loot=true,
}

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
    Tasks.deferred, activity, active_key = {}, {}, nil
    family_wait={}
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

function Tasks.group(task)
    return task.recovery_key or task.key
end

local function family(task)
    local id=task.module and task.module.id
    if id=="vaal" and task.kind=="goto" then return "vaal_search" end
    if id=="chests" or id=="vaal" and task.kind=="chest" then return "chests" end
    return nil
end

function Tasks.family_blocked(task, now)
    local f=family(task)
    local w=f and family_wait[f]
    return w~=nil and now<w.until_at
end

function Tasks.is_deferred(key, now)
    local d = Tasks.deferred[key]
    return d ~= nil and now < d.until_at
end

function Tasks.can_defer(task, ctx)
    if not task or not task.module or not optional[task.module.id] or not ctx.bot or ctx.bot.phase~="map" or ctx.bot.story_on() then return false end
    if task.boss or task.kind=="boss" or task.kind=="bossloot" or task.kind=="wait_loot" or task.kind=="rewards" then return false end
    if ctx.bot.map and ctx.bot.map.sub then return false end
    if ctx.me then
        local okA,arena=pcall(ctx.me.get_stat,ctx.me,"in_active_boss_arena")
        if okA and (arena==true or type(arena)=="number" and arena>0) then return false end
    end
    local okB,bar=pcall(core.game_ui.get_boss_bar)
    if okB and bar and bar.visible==true then return false end
    if task.module.id=="specials" then return false end -- includes mandatory boss mechanics
    if task.module.id=="abyss" and (tostring(task.key):find("^abyss_boss") or tostring(task.key):find("^abyss_arena") or tostring(task.key):find("^abyss_door")) then return false end
    if task.module.id=="breach" and tostring(task.label):find("^Resume") then return false end
    if task.module.id=="wildwood" and task.kind=="wildwood_leave" then return false end
    if task.module.id=="clear" and task.kind~="explore" and task.kind~="goto" and task.kind~="icon" and task.kind~="fight" then return false end
    if tostring(task.key):find("^ritual_active:") or tostring(task.key):find("^ritual_return:") then return false end
    return true
end

-- Progress means a new closest approach or actual combat/encounter change,
-- never an accepted click, a changed status, or returning to an old cell.
function Tasks.observe(task, ctx)
    if not Tasks.can_defer(task,ctx) then active_key=nil; return false end
    local key=Tasks.group(task)
    local w=activity[key]
    local p=ctx.pos
    local d=task.cell and straight(p,task.cell) or math.huge
    local map=ctx.bot.map or {}
    local hp, encounter
    if task.entity_id then
        local e=core.object_manager.get_entity(task.entity_id)
        if e then
            local ok,h=pcall(e.get_health,e)
            if ok then hp=tonumber(h) end
            if task.module.id=="vaal" and task.kind=="beacon" then
                local okS,s=pcall(e.get_state_machine,e)
                if okS and type(s)=="table" then encounter=table.concat({tostring(s.activated),tostring(s.progress),tostring(s.alive_mons),tostring(s.alive_bosses)},":") end
            end
        end
    end
    if not w then
        w={elapsed=0,best=d,hp=hp,entity=task.entity_id,kills=map.kills,loot=map.loot,encounter=encounter,at=ctx.now}
        activity[key]=w
    else
        local mid = task.module.id
        local combat_progress = mid ~= "checkpoints" and mid ~= "doors" and mid ~= "shrines"
            and mid ~= "chests" and mid ~= "breakables" and mid ~= "loot"
            and task.kind ~= "goto" and task.kind ~= "icon"
        local changed=(w.entity==task.entity_id and hp and w.hp and hp<w.hp)
            or (combat_progress and (map.kills or 0)>(w.kills or 0))
            or (mid=="loot" and (map.loot or 0)>(w.loot or 0))
            or (encounter and w.encounter and encounter~=w.encounter)
        if d<w.best-3 or changed then
            w.elapsed=0;w.best=math.min(w.best,d)
        elseif active_key==key then
            w.elapsed+=math.min(math.max(0,ctx.now-w.at),2000)
        end
        w.hp,w.entity,w.kills,w.loot,w.encounter,w.at=hp,task.entity_id,map.kills,map.loot,encounter,ctx.now
    end
    active_key=key
    return w.elapsed>=INACTIVE_MS
end

function Tasks.defer(task, ctx, note)
    local key=Tasks.group(task)
    local d=Tasks.deferred[key]
    local n=(d and d.tries or 0)+1
    local wait=math.min(120000,DEFER_MS*2^(n-1))
    Tasks.deferred[key]={until_at=ctx.now+wait,tries=n,at=ctx.now}
    activity[key]=nil
    active_key=nil
    if task.module then plans[task.module]=nil end
    if task.module and task.module.id=="essence" and task.entity_id then
        local c=require("bot.crystals").get(task.entity_id)
        if c and not c.opened then c.clicks,c.clicked_at=nil,nil end
        if ctx.act.reset_essence_aim then ctx.act.reset_essence_aim(task.entity_id) end
    end
    Tasks.current=nil
    Tasks.note=task.label..": "..note
    core.log(string.format("Bot: deferring %s [%s] for %.0fs (attempt %d): %s",tostring(task.label),tostring(task.key),wait/1000,n,tostring(note)))
    local f=family(task)
    if f then
        local prev=family_wait[f]
        local tries=(prev and prev.tries or 0)+1
        -- Different IDs for the same side objective must not bypass recovery.
        -- Allow two later attempts; the third stall skips that optional family
        -- for the area. Verified live beacon encounters remain eligible.
        family_wait[f]={tries=tries,until_at=tries>=3 and math.huge or ctx.now+60000}
        core.log("Bot: optional objective family "..f..(tries>=3 and " deferred for rest of area" or " deferred for 60s"))
    end
end

-- A deferred optional task gets another chance when no productive work is
-- available, but never bounce back immediately after the first refusal.
function Tasks.retry_early(task, now)
    local d=Tasks.deferred[Tasks.group(task)]
    return d and d.tries==1 and now-d.at>=5000
end

local function usable(task, ignore_defer)
    return task and task.key and not Tasks.done[task.key] and not Tasks.blacklist[task.key] and (task.score or 0) > 0
        and (Tasks.waiting[task.key] == nil or core.get_update_time() >= Tasks.waiting[task.key])
        and (ignore_defer or not Tasks.is_deferred(Tasks.group(task),core.get_update_time()))
        and not Tasks.family_blocked(task,core.get_update_time())
end

function Tasks.collect(modules, ctx)
    local list, deferred = {}, {}
    Tasks.first_deferred_at=nil
    plan_due(modules, ctx)
    for _, m in ipairs(modules) do
        local p = plans[m]
        for _, t in ipairs(p and p.out or {}) do
            t.score = t.worth
            if usable(t) then list[#list + 1] = t end
            if usable(t,true) and Tasks.is_deferred(Tasks.group(t),ctx.now) then
                local d=Tasks.deferred[Tasks.group(t)]
                if d.tries==1 then
                    Tasks.first_deferred_at=math.min(Tasks.first_deferred_at or math.huge,d.at+5000)
                    if Tasks.retry_early(t,ctx.now) then deferred[#deferred+1]=t end
                end
            end
        end
    end
    local only_clear=true
    for _,t in ipairs(list) do
        if t.module.id~="clear" or t.kind=="fight" or t.kind=="boss" or t.kind=="bossloot" or t.kind=="wait_loot" then only_clear=false;break end
    end
    local early=(#list==0 or ctx.revisit_deferred and only_clear) and #deferred>0
    if early then list=deferred end
    pcall(apply_distance, list, ctx)
    table.sort(list, function(a, b) return a.score > b.score end)
    if early and list[1] then
        local group=Tasks.group(list[1])
        Tasks.deferred[group].until_at=ctx.now
        local picked={}
        for _,t in ipairs(list) do if Tasks.group(t)==group then picked[#picked+1]=t end end
        list=picked
    end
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
    if task then task.state, task.chosen_at = nil, now end
    Tasks.current = task
    return task
end

local MIN_HOLD_MS = 4000
local YIELDS = { cleanup = true, monster = true, chest = true, scout = true, prepare = true, standalone = true }

local RETURN_MS = 60000
local STAY_MS, STAY_MAX_MS = 15000, 60000
local STAY_FACTOR = 4
local STAY_FAR = 60
local left = {}
local routing = {}

function Tasks.forget_returns()
    left = {}
    routing = {}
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
    return take(best, now)
end

-- Search tasks can regenerate their frontier ID whenever the player moves.
-- Keep one route anchor and use local, reachable detours instead of competing
-- distance-weighted searches sending the player in opposite directions.
local function route_kind(t)
    if not t or not t.cell then return nil end
    local key=tostring(t.key)
    if t.boss or key=="boss_spot" or key:find("^boss_hint:") then return "boss" end
    if key=="exped_leftover" then return "known" end
    if key:find("^wildwood_objective:") or key:find("^exped_explore:") or key:find("^explore:") then return "search" end
    return nil
end

local function route_distance(t)
    return tonumber(t.path) or tonumber(t.straight) or math.huge
end

local function route_eligible(t)
    return t and t.cell and t.cell.x and t.cell.y and not t.unreachable and (t.score or 0)>0
end

local function closest_route(list,cur,ctx,best)
    if not ctx or not ctx.bot or ctx.bot.phase~="map" or ctx.bot.story_on() or (ctx.bot.map and ctx.bot.map.sub) then return nil end
    local fresh=cur and find(list,cur.key)
    local current_kind=route_kind(fresh)
    local best_kind=route_kind(best)
    -- Never replace urgent combat, real boss mechanics, active encounters or
    -- a selected concrete interaction with speculative exploration.
    if best and (best.interrupt or best.kind=="bossloot" or best.kind=="wait_loot") then return nil end
    if fresh and not current_kind and routing.detour_key==fresh.key and route_eligible(fresh) then return fresh end
    local anchor,near
    for _,t in ipairs(list) do
        if route_kind(t)=="boss" and route_eligible(t) then
            if t.key==routing.boss_key then anchor=t; break end
            if not near or route_distance(t)<route_distance(near) then near=t end
        end
    end
    anchor=anchor or near
    if anchor then routing.boss_key=anchor.key else routing.boss_key=nil end
    if not anchor and not current_kind and not best_kind then return nil end
    if anchor and anchor.boss and route_distance(anchor)<=35 then return anchor end

    local pos=ctx.pos
    local selected
    if anchor and pos then
        -- Only an actual nearby objective, not another blind exploration
        -- request, can divert the route. Limit backtracking by total detour.
        local direct=straight(pos,anchor.cell)
        for _,t in ipairs(list) do
            if t~=anchor and route_eligible(t) and (route_kind(t)=="known" or (not route_kind(t) and (t.entity_id or t.icon)))
                and not t.boss and t.kind~="boss" and t.kind~="bossloot" then
                local d=straight(pos,t.cell)
                local extra=d+straight(t.cell,anchor.cell)-direct
                if d<=70 and extra<=28 and route_distance(t)<=d+45 and
                    (not selected or route_distance(t)<route_distance(selected)) then selected=t end
            end
        end
        -- Finish a real excavation already chosen along the route; a new
        -- score alone cannot turn the character around.
        if current_kind=="known" and route_eligible(fresh) then selected=fresh end
        -- Finish this frontier tile before moving to another boss hint, unless
        -- an actual local encounter has appeared on the way.
        if not selected then selected=anchor end
    else
        -- No boss coordinate yet: commit to the current reachable frontier.
        -- When it disappears/reaches/fails, take the closest new route target.
        if current_kind and route_eligible(fresh) then selected=fresh end
        if not selected then
            for _,t in ipairs(list) do
                if route_eligible(t) and route_kind(t) and
                    (not selected or route_distance(t)<route_distance(selected)) then selected=t end
            end
        end
        -- A real interaction right beside the character wins over a search.
        for _,t in ipairs(list) do
            if not route_kind(t) and route_eligible(t) and (t.entity_id or t.icon) and route_distance(t)<=35 and
                (not selected or route_distance(t)<route_distance(selected)) then selected=t end
        end
    end
    routing.detour_key=selected and not route_kind(selected) and selected.key or nil
    if selected and routing.logged~=selected.key then
        routing.logged=selected.key
        core.log("Bot: route priority: "..tostring(selected.label)..(anchor and (" toward "..tostring(anchor.label)) or " (closest reachable objective)"))
    end
    return selected
end

function Tasks.choose(list,ctx)
    local now = core.get_update_time()
    local cur = Tasks.current
    local best = list[1]
    -- Loot from a confirmed boss death takes priority over new encounters.
    local bossloot=nil
    for _,t in ipairs(list) do
        if t.kind=="bossloot" and (not bossloot or (t.straight or math.huge)<(bossloot.straight or math.huge)) then bossloot=t end
    end
    if bossloot and (not cur or cur.key~=bossloot.key) then return cur and switch(cur,bossloot,now) or take(bossloot,now) end
    -- Never interrupt an already active Ritual just to open a new crystal.
    local active_ritual
    if not bossloot then
        for _, t in ipairs(list) do
            if tostring(t.key):find("^ritual_active:") or tostring(t.key):find("^ritual_return:") then
                active_ritual=t
                break
            end
        end
        if active_ritual and (not cur or cur.key~=active_ritual.key) then
            return cur and switch(cur,active_ritual,now) or take(active_ritual,now)
        end
    end
    -- A known unopened crystal in the immediate area must not lose its
    -- first opening interaction to gold/loot or captive kill objectives.
    -- These proposals have already passed the normal task eligibility gates.
    local urgent, distance=nil,math.huge
    for _, t in ipairs(list) do
        if t.module and t.module.id=="essence" and t.data and t.data.essence_urgent then
            local d=tonumber(t.straight) or math.huge
            if d<=75 and (not urgent or d<distance) then urgent,distance=t,d end
        end
    end
    if bossloot then best=bossloot
    elseif active_ritual then best=active_ritual
    elseif urgent and (not cur or cur.key~=urgent.key) then
        return cur and switch(cur,urgent,now) or take(urgent,now)
    elseif urgent then
        best=urgent
    end
    if not bossloot and not active_ritual and not urgent then
        local routed=closest_route(list,cur,ctx,best)
        if routed then
            if not cur then return take(routed,now) end
            if routed.key~=cur.key then return switch(cur,routed,now) end
            if routed~=cur then
                for k,v in pairs(routed) do if k~="state" and k~="chosen_at" then cur[k]=v end end
                cur.unreachable=routed.unreachable
            end
            return cur
        end
    end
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
        if not fresh then return best and switch(cur, best, now) or take(best, now) end
        if fresh ~= cur then
            for k, v in pairs(fresh) do
                if k ~= "state" and k ~= "chosen_at" then cur[k] = v end
            end
            cur.unreachable = fresh.unreachable
        end
        local held = now - (cur.chosen_at or 0) < MIN_HOLD_MS
        if best and best.key ~= cur.key and ((best.grab and not cur.grab) or (best.interrupt and not cur.interrupt) or (not held and best.score > cur.score * SWITCH_MARGIN and not staying(cur, best, now))) then return switch(cur, best, now) end
        return cur
    end
    return take(best, now)
end

function Tasks.finish(task, status, note)
    if not task then return end
    if task.module then plans[task.module] = nil end
    if status == "done" then
        if not task.repeatable then Tasks.done[task.key] = true end
        if task.module and task.module.id == "doors" then Tasks.reopen() end
        if not task.recovery_key or note=="killed" or note=="beacon cleared" then activity[Tasks.group(task)]=nil end
        if not task.repeatable and not task.recovery_key then Tasks.deferred[Tasks.group(task)]=nil end
        local f=family(task)
        if f=="chests" and note~="gone" and note~="used" and note~="skipped" then
            family_wait[f]=nil
        end
    elseif status == "fail" then
        if tostring(note):find("no_way", 1, true) then Tasks.no_way[task.key] = true end
        local counts, limit = Tasks.failed, task.max_fails or FAILS_TO_BLACKLIST
        if task.retry_path and Tasks.path_blocked(note) then counts, limit = Tasks.path_fails, PATH_TRIES end
        -- Mandatory bosses must remain eligible after a navigation failure.
        if task.boss and (Tasks.path_blocked(note) or tostring(note):find("going back and forth",1,true) or tostring(note):find("stuck",1,true)) then
            counts, limit = Tasks.path_fails, math.huge
        end
        local n = (counts[task.key] or 0) + 1
        counts[task.key] = n
        if counts == Tasks.path_fails then
            Tasks.waiting[task.key] = core.get_update_time() + (task.boss and 2000 or math.min(PATH_WAIT_MS * 2 ^ (n - 1), PATH_WAIT_MAX_MS))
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
    if status=="fail" and Tasks.can_defer(task,ctx) then
        local why=tostring(note or "")
        if Tasks.path_blocked(note) or why:find("going back and forth",1,true) or why:find("stuck",1,true) then status="defer" end
    end
    if status == "defer" then
        if Tasks.can_defer(task,ctx) then Tasks.defer(task,ctx,note or "no progress")
        else Tasks.finish(task,"fail",note) end
    elseif status == "done" or status == "fail" then Tasks.finish(task, status, note) end
    return status, note
end

return Tasks
