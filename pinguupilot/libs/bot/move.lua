local Move = {}

local LOOKAHEAD = 18
local SPRINT_LOOKAHEAD = 32
local REACHED_WAYPOINT = 7
local REPATH_GOAL_SHIFT = 6
local REPATH_DRIFT = 25
local STUCK_MS = 2000
local STUCK_CELLS = 3
local IDLE_REISSUE_MS = 400
local SIDESTEP = 12
local ROLL_AFTER_MS = 700
local ROLL_GAP_MS = 1200
local watch = { attempt = -math.huge, sequence = 0 }
local function watch_reset()
    watch.anchor, watch.pause_until = nil, nil
    watch.attempt = -math.huge
end
local function watch_observe(now, pos, area, active, delay)
    if not active then watch.anchor = nil; return false end
    local a = watch.anchor
    if not a or a.area ~= area or now < a.seen or now - a.seen > 1250
        or (pos.x-a.x)^2 + (pos.y-a.y)^2 >= 4 then
        watch.anchor = { x=pos.x, y=pos.y, area=area, since=now, seen=now }
        return false
    end
    a.seen = now
    return now - a.since > delay
end

local goal = nil
local path = nil
local job = nil
local waypoint = nil
local ticket = nil
local issued_at = -math.huge
local anchor = nil
local stuck_level = 0
local SEAM_ROLL_MS = 1500
local last_pos = nil
local rolls = nil
local last_call = -math.huge
local CALL_GAP_MS = 250
local NEW_LEG = 25
local LINK_SEARCH = 40

Move.status = "idle"
Move.path = nil
Move.mouse_fallback = false
Move.avoid_danger = true
Move.native_why = nil

local logged_why = nil
local tracked = {}
local last_result = {}

function Move.track(ticket, label)
    if ticket then tracked[#tracked + 1] = { ticket = ticket, label = label } end
end

function Move.poll_tracked()
    local keep = {}
    for _, t in ipairs(tracked) do
        local r, why = core.combat.poll_action(t.ticket)
        if not r and why == "pending" then
            keep[#keep + 1] = t
        else
            local text = r and ("ok started=" .. tostring(r.started) .. " ret=" .. tostring(r.ret) .. " path=" .. tostring(r.path) .. " gate=" .. tostring(r.gate))
                or ("refused: " .. tostring(why))
            Move.last_action = t.label .. ": " .. text
            if last_result[t.label] ~= text then
                last_result[t.label] = text
                core.log("Bot: " .. t.label .. " -> " .. text)
            end
        end
    end
    tracked = keep
end
local closed_at = -math.huge

function Move.context()
    local c, why = core.combat.get_context({ unattended = true })
    if c or not tostring(why):find("ui_open", 1, true) then return c, why end
    local now = core.get_update_time()
    if now - closed_at < 250 then return nil, why end
    closed_at = now
    for _, panel in ipairs({ "inventory", "stash", "atlas", "world_map" }) do
        if core.game_ui.is_open(panel) == true then pcall(core.game_ui.close, panel) end
    end
    core.game_ui.close_panels()
    return core.combat.get_context({ unattended = true })
end

local function note_refusal(why)
    Move.native_why = tostring(why)
    if logged_why ~= Move.native_why then
        logged_why = Move.native_why
        core.log_warning("Bot: direct movement refused: " .. Move.native_why)
    end
end

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end
Move.dist = dist

local function move_skill_key()
    for _, sk in ipairs(require("snapshot").skills() or {}) do
        if tostring(sk.id or ""):lower() == "move" then return sk.skill_key or sk.instance_id end
    end
    return nil
end

function Move.stop_moving()
    if Move.sprint_stop then Move.sprint_stop("movement stopped") end
    watch_reset()
    local keep = {}
    for _, t in ipairs(tracked) do
        if t.label ~= "move" then keep[#keep + 1] = t end
    end
    tracked = keep
    if job then pcall(job.cancel, job) end
    goal, path, job, waypoint = nil, nil, nil, nil
    Move.wait_since = nil
    Move.search_watch = nil
    local key = move_skill_key()
    if key then core.combat.release_skill(key, { queued = true }) end
end

function Move.release_all()
    watch_reset()
    pcall(core.combat.cancel_actions)
    tracked = {}
    if Move.sprint_stop then Move.sprint_stop("stopped") end
    local key = move_skill_key()
    if key then core.combat.release_skill(key, { queued = true }) end
end

function Move.reset(keep_job)
    Move.move_logged = false
    if job and not keep_job then pcall(job.cancel, job) end
    goal, path, job, waypoint, ticket = nil, nil, nil, nil, nil
    Move.wait_since = nil
    Move.search_watch = nil
    issued_at = -math.huge
    anchor, stuck_level, last_pos = nil, 0, nil
    Move.path = nil
    Move.status = "idle"
end

local function world(cell)
    return core.nav.grid_to_world(cell.x, cell.y)
end

local FENCE_LIFE_MS = 400
local ROLL_LENGTH = 20
local fence = nil

function Move.set_fence(f)
    fence = f
end

function Move.fenced(cell)
    if not fence or core.get_update_time() - fence.at > FENCE_LIFE_MS then return false end
    return (cell.x - fence.x) ^ 2 + (cell.y - fence.y) ^ 2 > fence.r * fence.r
end

local function inside_fence(cell)
    if not Move.fenced(cell) then return cell end
    local dx, dy = cell.x - fence.x, cell.y - fence.y
    local k = fence.r / math.sqrt(dx * dx + dy * dy)
    return { x = math.floor(fence.x + dx * k + 0.5), y = math.floor(fence.y + dy * k + 0.5) }
end

local function roll_leaves_fence(pos, cell)
    local dx, dy = cell.x - pos.x, cell.y - pos.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.5 then return Move.fenced(pos) end
    local land = { x = pos.x + dx / len * ROLL_LENGTH, y = pos.y + dy / len * ROLL_LENGTH }
    if not Move.fenced(land) then return false end
    return (land.x - fence.x) ^ 2 + (land.y - fence.y) ^ 2 >= (pos.x - fence.x) ^ 2 + (pos.y - fence.y) ^ 2
end

function Move.issue(cell)
    cell = inside_fence(cell)
    local w = world(cell)
    if not w then return false, "no_world_point" end
    for _, t in ipairs(tracked) do
        if t.label == "move" then watch.attempt = core.get_update_time(); return true end
    end
    local ctx, cwhy = Move.context()
    if ctx then
        watch.attempt = core.get_update_time()
        if not Move.move_logged then
            Move.move_logged = true
            core.log(string.format("Bot: sending move_to (%.0f, %.0f, %.0f)", w.x, w.y, w.z or 0))
        end
        local r, why = core.combat.move_to(w, ctx)
        if r then
            ticket = r.ticket
            Move.native_why = nil
            Move.track(r.ticket, "move")
            return true
        end
        note_refusal(why)
    else
        note_refusal("no context: " .. tostring(cwhy))
    end
    if not Move.mouse_fallback then return false, "direct movement refused: " .. tostring(Move.native_why) end
    local ok, why = core.input.move_to(w)
    if ok then watch.attempt = core.get_update_time() end
    return ok, why
end

local SHUT_REGION_MS = 30000
local SEARCH_BUDGET_MS = 20
local shut_regions = {}
local searches = { ms = 0, n = 0, logged = -math.huge }
local SPOT_KEEP_MS = 700
local SPOTS_MAX = 200
local spots, spots_n = {}, 0

Move.region = nil

function Move.forget_regions()
    shut_regions = {}
    spots, spots_n = {}, 0
end

function Move.part(cell)
    local region = Move.region and Move.region(cell)
    local me = region and core.object_manager.get_local_player()
    local pos = me and me:get_position()
    if not pos then return nil end
    if Move.region(pos) == region then return "open" end
    return core.get_update_time() < (shut_regions[region] or 0) and "shut" or nil
end

local function search(x, y, range)
    local near = core.nav.find_walkable_cell(x, y, range)
    if not near then return nil end
    local region = Move.region and Move.region(near)
    local me = region and core.object_manager.get_local_player()
    local pos = me and me:get_position()
    if region and pos and Move.region(pos) == region then return near end
    local now = core.get_update_time()
    local area = region or math.floor(near.x / 64) .. ":" .. math.floor(near.y / 64)
    if now < (shut_regions[area] or 0) then return core.nav.find_walkable_cell(x, y, range, { reachable = true }) end
    shut_regions[area] = now + SHUT_REGION_MS
    local cell = core.nav.find_walkable_cell(x, y, range, { reachable = true, links = true })
    if cell and (not region or Move.region(cell) == region) then shut_regions[area] = nil end
    return cell
end

function Move.spot(x, y, range, force)
    x, y = math.floor(x), math.floor(y)
    local started = core.get_update_time()
    local id = x .. ":" .. y .. ":" .. range
    local known = spots[id]
    if known and started - known.at < SPOT_KEEP_MS then return known.cell end
    if not force and searches.ms > SEARCH_BUDGET_MS then return nil, "later" end
    local cell = search(x, y, range)
    local now = core.get_update_time()
    if not known then spots_n += 1 end
    if spots_n > SPOTS_MAX then spots, spots_n = {}, 1 end
    spots[id] = { at = now, cell = cell }
    searches.ms += now - started
    searches.n += 1
    if searches.ms > SEARCH_BUDGET_MS and now - searches.logged > 5000 then
        searches.logged = now
        core.log(string.format("Bot: %d way searches took %.0f ms in one tick, last %.0f ms to %d,%d within %d: %s", searches.n, searches.ms, now - started, x, y, range, cell and "found" or "closed off"))
    end
    return cell
end

local LINK_TRIES = 3
local LINK_REST_MS = 300000
local LINK_RADIUS = 6
local links = { tries = {}, dead = {}, area = nil }
local CROSS_COOLDOWN_MS = 15000
local crossing = {}

function Move.note_crossing(pos, now)
    crossing.pending = { pos = pos, at = now }
end

function Move.crossing_blocked(pos, now)
    if crossing.arrival then
        local a=core.object_manager.get_current_area()
        if now>=crossing.arrival.until_at then crossing.arrival=nil
        elseif a and a:get_id()==crossing.arrival.area then
            local me=core.object_manager.get_local_player(); local p=me and me:get_position()
            if p then
                crossing.area,crossing.landing,crossing.until_at=a:get_id(),p,crossing.arrival.until_at
                crossing.arrival=nil
            end
        end
    end
    if not pos or not crossing.landing or now>=crossing.until_at then return false end
    local area = core.object_manager.get_current_area()
    return pos and crossing.landing and area and crossing.area == area:get_id()
        and now < crossing.until_at and dist(pos, crossing.landing) <= 15
end

function Move.crossed(at)
    if not at or not at.to then return end
    local area = core.object_manager.get_current_area()
    if not area then return end
    crossing.area, crossing.landing = area:get_id(), {x=at.to.x,y=at.to.y}
    crossing.until_at, crossing.pending = core.get_update_time()+CROSS_COOLDOWN_MS, nil
    watch_reset()
end

function Move.crossing_area_changed(area)
    local p = crossing.pending
    crossing.pending = nil
    if not p or core.get_update_time()-p.at > CROSS_COOLDOWN_MS or not area then return end
    if area:is_town() or area:is_hideout() then return end
    crossing.arrival={area=area:get_id(),until_at=core.get_update_time()+CROSS_COOLDOWN_MS}
    watch_reset()
end

local function links_here()
    local a = core.object_manager.get_current_area()
    local id = a and a:get_id()
    if links.area ~= id then links = { tries = {}, dead = {}, area = id } end
    return links
end

local function link_used(id, at, now)
    local l = links_here()
    local t = l.tries[id]
    if not t or now - t.at > 10000 then t = { n = 0 } end
    t.n, t.at = t.n + 1, now
    l.tries[id] = t
    if t.n <= LINK_TRIES then return true end
    l.tries[id] = nil
    l.dead[id] = { x = math.floor(at.x), y = math.floor(at.y), radius = LINK_RADIUS, till = now + LINK_REST_MS }
    return false
end

local function dead_links()
    local out, now = nil, core.get_update_time()
    for id, d in pairs(links_here().dead) do
        if now >= d.till then
            links.dead[id] = nil
        else
            out = out or {}
            out[#out + 1] = { x = d.x, y = d.y, radius = d.radius }
        end
    end
    return out
end

local function unavailable_stairs()
    local out=dead_links() or {}
    -- Exclude the return pad from stair selection, not ordinary walkable
    -- terrain: blocking the landing on the grid could trap the player there.
    if Move.crossing_blocked(crossing.landing,core.get_update_time()) then
        out[#out+1]={x=crossing.landing.x,y=crossing.landing.y,radius=15}
    end
    return out
end

function Move.links_work()
    return dead_links() == nil
end

local WALL_FIRST, WALL_GROW, WALL_MAX, WALL_GAP = 20, 6, 6, 4
local WALL_KEEP_MS = 120000
local WALL_SEARCH_MS = 2500
local walls = { list = {}, area = nil }

local function walls_here()
    local a = core.object_manager.get_current_area()
    local id = a and a:get_id()
    if walls.area ~= id then walls = { list = {}, area = id } end
    local now = core.get_update_time()
    for i = #walls.list, 1, -1 do
        if now >= walls.list[i].till then table.remove(walls.list, i) end
    end
    return walls.list
end

local function walls_between(from, dest)
    local out = nil
    for _, w in ipairs(walls_here()) do
        if dist(from, w) > w.radius and dist(dest, w) > w.radius then
            out = out or {}
            out[#out + 1] = { x = w.x, y = w.y, radius = w.radius }
        end
    end
    return out
end

local function enemy_beside(pos)
    for _, e in ipairs(core.object_manager.get_entities({ kind = "monster", max_distance = 25 }) or {}) do
        if e:is_alive() == true and e:is_hostile() == true and e:is_targetable() == true then return true end
    end
    return false
end

local function add_wall(pos)
    local list = walls_here()
    if not path or #list >= WALL_MAX or enemy_beside(pos) then return false end
    local radius = WALL_FIRST + WALL_GROW * #list
    local first, fd = 1, math.huge
    for i, c in ipairs(path) do
        local d = dist(pos, c)
        if d < fd then first, fd = i, d end
    end
    for i = first, #path do
        local c = path[i]
        if c.via then return false end
        if dist(pos, c) >= radius + WALL_GAP then
            if goal and dist(goal.dest or goal, c) <= radius then return false end
            list[#list + 1] = { x = math.floor(c.x), y = math.floor(c.y), radius = radius, till = core.get_update_time() + WALL_KEEP_MS }
            core.log(string.format("Bot: something not on the map blocks the way at %.0f,%.0f, looking for a way around %.0f,%.0f", pos.x, pos.y, c.x, c.y))
            return true
        end
    end
    return false
end

local Stairs = require("bot.stairs")
local HOP_REACHED = 8

local function hop_cell(hop)
    return { x = hop.x, y = hop.y, via = true, via_kind = "telepad", lands = hop.lands }
end

local PACE_MS, PACE_WALKED, PACE_WAYS = 15000, 400, 3
local PACE_FAR, PACE_CLOSER, PACE_SAME = 60, 15, 40
local PACE_RATIO, PACE_WINDOW_MS = 3, 30000
local STRAIGHT_MS = 30000
local pace = nil
local straight_until = -math.huge

local function avoiding()
    return Move.avoid_danger and core.get_update_time() >= straight_until
end

local function check_pace(now, pos, cell)
    local far = dist(pos, cell)
    if not pace or dist(pace, cell) > PACE_SAME or now - pace.seen > PACE_MS or far < PACE_FAR then
        pace = { x = cell.x, y = cell.y, best = far, at = now, seen = now, walked = 0, ways = 0, px = pos.x, py = pos.y }
        return nil
    end
    local step = dist(pos, { x = pace.px, y = pace.py })
    pace.seen, pace.px, pace.py = now, pos.x, pos.y
    pace.walked += step
    if far < pace.best - PACE_CLOSER then
        pace.best, pace.at, pace.walked, pace.ways, pace.straight, pace.x1 = far, now, 0, 0, nil, nil
        return nil
    end
    if not pace.x1 then pace.x1, pace.x2, pace.y1, pace.y2 = pos.x, pos.x, pos.y, pos.y end
    pace.x1, pace.x2 = math.min(pace.x1, pos.x), math.max(pace.x2, pos.x)
    pace.y1, pace.y2 = math.min(pace.y1, pos.y), math.max(pace.y2, pos.y)
    if now - pace.at < PACE_MS or pace.walked < PACE_WALKED or pace.ways < PACE_WAYS then return nil end
    local dx, dy = pace.x2 - pace.x1, pace.y2 - pace.y1
    if pace.walked < PACE_RATIO * math.sqrt(dx * dx + dy * dy) then
        if now - pace.at > PACE_WINDOW_MS then pace.at, pace.walked, pace.ways, pace.x1 = now, 0, 0, nil end
        return nil
    end
    core.log(string.format("Bot: back and forth to %.0f,%.0f: at %.0f,%.0f, walked %.0f cells in %.0f s with %d ways, never closer than %.0f, now %d cells of path%s, %s", cell.x, cell.y, pos.x, pos.y,
        pace.walked, (now - pace.at) / 1000, pace.ways, pace.best, path and #path or 0, goal and goal.hop and ", over a link" or "", pace.straight and "giving up on it" or "going straight through the danger"))
    if pace.straight then
        pace = nil
        return "give_up"
    end
    pace.at, pace.walked, pace.ways, pace.straight, pace.x1 = now, 0, 0, true, nil
    straight_until = now + STRAIGHT_MS
    return "straight"
end

local function request_path(from, to, key, plain)
    if pace then pace.ways += 1 end
    from = core.nav.find_walkable_cell(from.x, from.y, 10) or from
    local dest = Move.spot(to.x, to.y, 20, true)
        or Move.spot(to.x, to.y, 45, true)
        or Move.spot(to.x, to.y, 90, true)
        or Move.spot(to.x, to.y, 150, true)
        or Move.spot(to.x, to.y, 250, true)
        or core.nav.find_walkable_cell(to.x, to.y, 30)
        or to
    local okH, hop = pcall(Stairs.next, from, dest, unavailable_stairs())
    if not okH then
        core.log("Bot: stairs not readable: " .. tostring(hop))
        hop = nil
    end
    if hop then
        local hj = nil
        if dist(from, hop) >= HOP_REACHED then
            hj = core.nav.find_path_job({ x = from.x, y = from.y }, { x = hop.x, y = hop.y }, { replaces = job, soft_margin = WALL_MARGIN, avoid_danger = avoiding() and { cost = 3000 } or nil })
            hop = hj and hop
        elseif job then
            pcall(job.cancel, job)
        end
        if hop then
            job = hj
            if not goal or goal.key ~= key then Move.wait_since = nil end
            goal = { x = to.x, y = to.y, key = key, from = { x = from.x, y = from.y }, dest = dest, hop = hop, sync_tried = true }
            waypoint = nil
            path = not hj and { hop_cell(hop) } or nil
            if path then
                Move.path = path
                Move.progress = 1
            end
            return true
        end
    end
    local opts = { replaces = job, soft_margin = WALL_MARGIN, blocked = dead_links() }
    if stuck_level > 0 and not plain then opts.live_blockers = true end
    if avoiding() then opts.avoid_danger = { cost = 3000 } end
    local around = not plain and walls_between(from, dest)
    local j, why
    if around then
        j, why = core.nav.find_path_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, { replaces = job, soft_margin = WALL_MARGIN, blocked = around, avoid_danger = opts.avoid_danger, max_expanded = 400000 })
        around = j ~= nil
    end
    if not j then j, why = core.nav.find_way_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, opts) end
    if not j and opts.avoid_danger then
        opts.avoid_danger = nil
        j, why = core.nav.find_way_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, opts)
    end
    if not j and tostring(why):find("goal_not_walkable", 1, true) then
        for _, r in ipairs({ 3, 6, 9, 12, 16, 20 }) do
            for k = 0, 7 do
                local a = k * math.pi / 4
                local c = { x = math.floor(dest.x + math.cos(a) * r + 0.5), y = math.floor(dest.y + math.sin(a) * r + 0.5) }
                local j2 = core.nav.find_way_job({ x = from.x, y = from.y }, c, opts)
                if j2 then
                    j, why, dest = j2, nil, c
                    break
                end
            end
            if j then break end
        end
    end
    if not j and tostring(why):find("goal_not_walkable", 1, true) then
        local dx, dy = to.x - from.x, to.y - from.y
        local len = math.sqrt(dx * dx + dy * dy)
        for _, step in ipairs({ 150, 100, 60 }) do
            if len > step then
                local sx, sy = from.x + dx / len * step, from.y + dy / len * step
                local c = Move.spot(sx, sy, 40)
                if c then
                    local j3 = core.nav.find_way_job({ x = from.x, y = from.y }, { x = c.x, y = c.y }, opts)
                    if j3 then
                        j, why, dest = j3, nil, { x = c.x, y = c.y }
                        break
                    end
                end
            end
        end
    end
    if not j then
        if job then pcall(job.cancel, job) end
        goal, job, path, waypoint = nil, nil, nil, nil
        local okS, sr = pcall(core.nav.is_reachable, { x = math.floor(to.x), y = math.floor(to.y) }, 20, { links = true })
        core.log(string.format("Bot: no way from %.0f,%.0f to %.0f,%.0f (tried %.0f,%.0f, reachable %s): %s", from.x, from.y, to.x, to.y, dest.x, dest.y,
            tostring(okS and sr), tostring(why)))
        return false, why
    end
    job = j
    if not goal or goal.key ~= key then Move.wait_since = nil end
    goal = { x = to.x, y = to.y, key = key, from = { x = from.x, y = from.y }, dest = dest, live = opts.live_blockers, around = around or nil }
    path, waypoint = nil, nil
    return true
end

local function cells_of(res)
    local cells = {}
    if not res.legs then
        for _, c in ipairs(res) do cells[#cells + 1] = { x = c.x, y = c.y } end
        return cells
    end
    for _, leg in ipairs(res.legs) do
        for _, c in ipairs(leg.path or {}) do cells[#cells + 1] = { x = c.x, y = c.y } end
        if leg.via then
            cells[#cells + 1] = { x = leg.via.x, y = leg.via.y, via = true, via_id = leg.via.entity_id, via_kind = leg.via.kind, lands = leg.via.lands }
        end
    end
    return cells
end

local function sync_path(from)
    if not goal or not goal.dest or goal.sync_tried or goal.around then return false end
    goal.sync_tried = true
    local ok, res, why = pcall(core.nav.find_way, { x = from.x, y = from.y }, { x = goal.dest.x, y = goal.dest.y })
    if ok and type(res) == "table" and (res.legs or res[1]) then
        local cells = cells_of(res)
        if #cells > 0 then
            if job then pcall(job.cancel, job) end
            job = nil
            path = cells
            Move.path = cells
            Move.progress = 1
            return true
        end
    end
    core.log("Bot: path search did not finish and the direct search failed: " .. tostring(ok and (why or res) or res) .. " (job: " .. tostring(Move.job_why) .. ")")
    return false
end

local shut_note = { at = -math.huge }

function Move.note_shut(to, why)
    local now = core.get_update_time()
    if now - shut_note.at < 30000 then return end
    shut_note.at = now
    local me = core.object_manager.get_local_player()
    local pos = me and me:get_position()
    if not pos then return end
    local rows = {}
    for _, e in ipairs(core.object_manager.get_entities({ has_type = "triggerable_blockage", max_distance = 250 }) or {}) do
        local okB, b = pcall(e.get_blockage, e)
        local p = e:get_position()
        if p and okB and type(b) == "table" and #rows < 25 then
            rows[#rows + 1] = string.format("%s %d,%d%s%s%s", tostring(e:get_path()):match("([^/]+)$") or "?", p.x, p.y, b.enabled and " shut" or " open", b.locked and " locked" or "", e:is_targetable() == true and " usable" or "")
        end
    end
    local over = {}
    for _, l in ipairs(core.nav.get_links() or {}) do
        if #over < 12 then over[#over + 1] = string.format("%s %d,%d>%d,%d", tostring(l.source), l.from.x, l.from.y, l.to.x, l.to.y) end
    end
    local usable = {}
    for _, e in ipairs(core.object_manager.get_entities({ max_distance = 80 }) or {}) do
        local k, p = e:get_kind(), e:get_position()
        if p and #usable < 12 and k ~= "monster" and k ~= "item" and k ~= "player" and e:is_targetable() == true then
            usable[#usable + 1] = string.format("%s %d,%d", tostring(e:get_path()):match("([^/]+)$") or "?", p.x, p.y)
        end
    end
    local dead = {}
    for _, d in ipairs(dead_links() or {}) do dead[#dead + 1] = d.x .. "," .. d.y end
    local at = { x = math.floor(to.x), y = math.floor(to.y) }
    core.log(string.format("Bot: no way (%s) from %d,%d to %d,%d: same ground %s, by foot %s, with crossings %s; closed things: %s; usable near: %s; crossings: %s; given up: %s", tostring(why), pos.x, pos.y, at.x, at.y,
        tostring(Move.region and Move.region(at) and Move.region(pos) == Move.region(at)), tostring(core.nav.is_reachable(at, 20)), tostring(core.nav.is_reachable(at, 20, { links = true })),
        table.concat(rows, " | "), table.concat(usable, " | "), table.concat(over, " | "), table.concat(dead, " | ")))
end

local function poll_path()
    if not job then return end
    local res, why = job:poll()
    Move.job_why = why
    if type(res) == "table" and (res.legs or res[1]) then
        local cells = cells_of(res)
        job = nil
        if #cells == 0 then
            path = nil
            goal.failed = "empty_path"
            return
        end
        if goal and goal.hop then cells[#cells + 1] = hop_cell(goal.hop) end
        path = cells
        Move.path = cells
        Move.progress = 1
    elseif why and why ~= "pending" then
        job = nil
        path = nil
        local w = tostring(why)
        if goal and (w == "stale" or w == "cancelled") and (goal.stale_retries or 0) < 3 then
            local n = (goal.stale_retries or 0) + 1
            local ok = request_path(goal.from or goal, goal, goal.key)
            if ok and goal then goal.stale_retries = n end
            Move.status = "path went stale, searching again"
            return
        end
        if goal and goal.around and w ~= "stale" and w ~= "cancelled" then
            walls.list = {}
            core.log("Bot: there is no way around (" .. w .. "), trying straight on again")
            if request_path(goal.from or goal, goal, goal.key, true) then return end
        end
        if goal and goal.live and w ~= "stale" and w ~= "cancelled" and request_path(goal.from or goal, goal, goal.key, true) then
            Move.status = "searching without live obstacles (" .. w .. ")"
            return
        end
        if goal and not goal.retried and (w:find("goal_not_walkable", 1, true) or w:find("start_not_walkable", 1, true)) then
            local g = goal
            local me = core.object_manager.get_local_player()
            local pos = me and me:get_position() or g.from
            local from = core.nav.find_walkable_cell(pos.x, pos.y, 10) or pos
            local dest = core.nav.find_walkable_cell(g.x, g.y, 30) or g.dest or g
            local j = core.nav.find_way_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, {})
            if j then
                job = j
                goal = { x = g.x, y = g.y, key = g.key, from = { x = from.x, y = from.y }, dest = { x = dest.x, y = dest.y }, retried = true }
                Move.status = "retrying the path (" .. w .. ")"
                return
            end
        end
        Move.status = "no path: " .. w
        goal.failed = why
        if w == "no_way" then Move.note_shut(goal.dest or goal, w) end
    end
end

local function nearest_index(pos, cells)
    local best, bd = 1, math.huge
    for i = 1, #cells do
        local d = dist(pos, cells[i])
        if d < bd then best, bd = i, d end
    end
    return best, bd
end
Move.nearest_index = nearest_index

function Move.travelling(now, pos)
    if not goal or now - last_call > 1500 then return false end
    if not path then return job ~= nil and dist(pos, goal) > 6 end
    if #path == 0 then return false end
    return dist(pos, path[#path]) > 6
end

function Move.safe_ahead(pos, limit)
    if not path then return nil end
    local first = nearest_index(pos, path)
    local walked, prev, checked = 0, pos, 0
    for i = first, #path do
        local c = path[i]
        if c.via then return nil end
        local step = dist(prev, c)
        walked, checked, prev = walked + step, checked + step, c
        if walked > limit then return nil end
        if checked >= 3 or i == #path then
            checked = 0
            local g = core.nav.get_danger({ x = math.floor(c.x), y = math.floor(c.y) })
            if g and not g.in_danger then return { x = c.x, y = c.y, safe = true } end
        end
    end
    return nil
end

local function segment_nearest(pos)
    local first = math.min(Move.progress or 1, #path)
    local last = #path
    for i = first, #path do
        if path[i].via then
            last = i
            break
        end
    end
    local best, bd = first, math.huge
    for i = first, last do
        local d = dist(pos, path[i])
        if d < bd then best, bd = i, d end
    end
    Move.progress = best
    return best, bd
end

local line_of = nil

local function lookahead(pos, range)
    local start = segment_nearest(pos)
    local pick = #path
    for i = start, #path do
        if path[i].via then return path[i] end
        if dist(pos, path[i]) >= (range or LOOKAHEAD) then
            pick = i
            break
        end
    end
    if line_of and pick > start then
        local i, tries = pick, 0
        while i > start and tries < 6 and not line_of(pos, path[i]) do
            i = math.max(start, i - math.max(1, math.floor((i - start) / 2)))
            tries = tries + 1
        end
        pick = i
    end
    return path[pick]
end

local CREEP_CELLS = 15
local CREEP_MS = 8000
local CREEP_FAR = 30
local creep = nil

local function check_creep(ctx, now, pos, cell, key)
    if not creep or creep.key ~= key or dist(pos, creep) >= CREEP_CELLS or dist(pos, cell) < CREEP_FAR or now - creep.seen > 2000 then
        creep = { key = key, x = pos.x, y = pos.y, at = now, seen = now, level = 0 }
        return nil
    end
    creep.seen = now
    if now - creep.at < CREEP_MS * (creep.level + 1) then return nil end
    creep.level += 1
    core.log(string.format("Bot: no way forward at %.0f,%.0f towards %.0f,%.0f, try %d", pos.x, pos.y, cell.x, cell.y, creep.level))
    if creep.level == 1 then
        add_wall(pos)
        stuck_level = 1
        return goal and request_path(pos, goal, goal.key) and "repath" or nil
    elseif creep.level == 2 then
        local a = math.random() * math.pi * 2
        local c = core.nav.find_walkable_cell(pos.x + math.cos(a) * CREEP_FAR, pos.y + math.sin(a) * CREEP_FAR, CREEP_CELLS, { reachable = true })
        if c then Move.roll(ctx, c) end
        stuck_level = 1
        return goal and request_path(c or pos, goal, goal.key) and "repath" or nil
    end
    creep = nil
    return "stuck"
end

local function check_stuck(now, pos)
    if not anchor or dist(pos, anchor) >= STUCK_CELLS then
        anchor = { x = pos.x, y = pos.y, at = now }
        stuck_level = 0
        return nil
    end
    if now - anchor.at < STUCK_MS then return nil end
    anchor.at = now
    stuck_level = stuck_level + 1
    if stuck_level == 1 then
        if goal then request_path(pos, goal, goal.key) end
        return "repath"
    elseif stuck_level == 2 then
        if goal and add_wall(pos) and request_path(pos, goal, goal.key) then return "repath" end
        local a = math.random() * math.pi * 2
        local c = core.nav.find_walkable_cell(pos.x + math.cos(a) * SIDESTEP, pos.y + math.sin(a) * SIDESTEP, SIDESTEP, { reachable = true })
        if c then
            Move.issue(c)
            waypoint = { x = c.x, y = c.y }
            issued_at = now
        end
        return "side step"
    end
    return "stuck"
end

local line_cache = { key = nil, at = -math.huge, ok = false }

local function clear_line(from, to)
    local now = core.get_update_time()
    local key = math.floor(from.x) .. ":" .. math.floor(from.y) .. ">" .. math.floor(to.x) .. ":" .. math.floor(to.y)
    if line_cache.key == key and now - line_cache.at < 500 then return line_cache.ok end
    local okR, r = pcall(core.nav.raycast, { x = from.x, y = from.y }, { x = to.x, y = to.y }, { layer = "walk" })
    local ok = okR and type(r) == "table" and r.blocked == false
    line_cache = { key = key, at = now, ok = ok }
    return ok
end

line_of = clear_line

local SPRINT_GOAL_GAP = 14
local SPRINT_EXPIRE_MS = 1100
local SPRINT_START_MS = 1500
local SPRINT_RETRY_MS = 5000
local sprint = { on = false, wanted_at = -math.huge, started_at = 0, seen = false, fails = 0, blocked_until = -math.huge, ended = nil }

local SPRINT_MIN_LEG = 45
local SPRINT_MIN_WAY = 55
local SPRINT_EXTEND_AT = 45
local SPRINT_EXTEND_MIN = 24
local SPRINT_GOAL_SHIFT = 18
local SPRINT_CHECK_MS = 1500
local SPRINT_MIN_GAIN = 12
local SPRINT_BAN_MS = 3000
local SPRINT_SEARCH_MS = 800
local SPRINT_NEAR_ENEMY = 20
local SPRINT_LOOK_MS = 200
local SPRINT_KEEP_RANGE = 45
local SPRINT_AHEAD = 10
local SPRINT_TURN = 0.5
local SPRINT_STEER_MS = 400
local WALL_MARGIN = 5

local function path_left(pos)
    if not path or #path == 0 then return nil end
    local bi, bd = 1, math.huge
    for i, p in ipairs(path) do
        local d = dist(pos, p)
        if d < bd then bi, bd = i, d end
    end
    local sum = bd
    for i = bi, #path - 1 do sum = sum + dist(path[i], path[i + 1]) end
    return sum
end

local function sprint_leg(pos, min_length, direction, min_dot)
    if not path then return nil end
    local bi, bd = 1, math.huge
    for i, p in ipairs(path) do
        local d = dist(pos, p)
        if d < bd then bi, bd = i, d end
    end
    local best = nil
    for i = bi, #path do
        if path[i].via then break end
        local d = dist(pos, path[i])
        if d >= (min_length or SPRINT_MIN_LEG) then
            if direction then
                local len=math.sqrt(direction.x^2+direction.y^2)
                if len<=0 or ((path[i].x-pos.x)*direction.x+(path[i].y-pos.y)*direction.y)/(d*len)<(min_dot or 0.85) then break end
            end
            if d > 125 then
                local point={x=pos.x+(path[i].x-pos.x)/d*100,y=pos.y+(path[i].y-pos.y)/d*100}
                if clear_line(pos,point) then best=point end
                break
            end
            if not clear_line(pos, path[i]) then break end
            best = path[i]
        end
    end
    return best
end

function Move.sprinting()
    return sprint.on and sprint.seen
end

function Move.sprint_holding()
    return sprint.on or sprint.prime ~= nil
end

function Move.sprint_stop(why)
    sprint.prime = nil
    if not sprint.on then return end
    local now = core.get_update_time()
    -- Release only the physical key that this plugin actually held. The
    -- SDK's input ownership releases this key even on focus loss/unload.
    local ok, r = pcall(core.input.release_key, sprint.vk)
    if not ok or not r then
        -- Focus/epoch changes auto-release script-owned keys.
        local good, guard = pcall(core.movement.get_sprint_guard)
        local input = core.input.get_state()
        if input.game_focused and input.epoch == sprint.input_epoch
            and (not good or type(guard) ~= "table" or guard.script_hold) then return end
    end
    sprint.vk = nil
    sprint.on = false
    local normal=why=="arrived" or why=="close to the goal" or why=="sprint leg complete" or why=="travel goal changed"
    sprint.blocked_until = math.max(sprint.blocked_until, now + (normal and 450 or 1200))
    sprint.settle_until = now + 300
    sprint.ended = why
    core.log(string.format("Bot: sprint ended: %s (held %.2fs, confirmed %s)",tostring(why),(now-sprint.started_at)/1000,tostring(sprint.seen)))
end

function Move.poll_sprint(now)
    searches.ms, searches.n = 0, 0
    if sprint.on then
        local input = core.input.get_state()
        if not input.game_focused or input.paused or input.epoch ~= sprint.input_epoch then
            Move.sprint_stop("input context changed")
        end
    end
    if sprint.on and now - sprint.wanted_at > SPRINT_EXPIRE_MS then Move.sprint_stop("not travelling") end
    if sprint.prime and now - sprint.wanted_at > SPRINT_EXPIRE_MS then sprint.prime = nil end
end

local function in_the_way(pos, target, r)
    if not r.x or dist(pos, r) <= SPRINT_NEAR_ENEMY then return true end
    if (r.x - pos.x) * (target.x - pos.x) + (r.y - pos.y) * (target.y - pos.y) <= 0 then return false end
    local ok, hit = pcall(core.nav.raycast, { x = pos.x, y = pos.y }, { x = r.x, y = r.y }, { layer = "walk" })
    return not (ok and type(hit) == "table" and hit.blocked == true)
end

local function look_for_enemies(ctx, target, range)
    local rows = require("snapshot").threats({ range = range, limit = 20 })
    if not rows then return true end
    for _, r in ipairs(rows) do
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false
            and not require("bot.crystals").blocks(r.id, r.entity)
            and not (r.entity and tostring(r.entity:get_path() or ""):find("TormentedSpirits", 1, true)) and in_the_way(ctx.pos, target, r) then
            return true
        end
    end
    return false
end

local function wall_ahead(pos, target)
    local from = sprint.trail
    if not from then
        sprint.trail = { x = pos.x, y = pos.y }
        return false
    end
    local step = dist(pos, from)
    if step < 3 then return sprint.wall == true end
    sprint.trail = { x = pos.x, y = pos.y }
    local hx, hy = (pos.x - from.x) / step, (pos.y - from.y) / step
    local way = dist(pos, target)
    local turn = way > 0 and (hx * (target.x - pos.x) + hy * (target.y - pos.y)) / way or 1
    -- A backward waypoint is never valid sprint steering, even on open ground.
    sprint.wall = turn < 0.15 or (turn < SPRINT_TURN and not clear_line(pos, { x = pos.x + hx * SPRINT_AHEAD, y = pos.y + hy * SPRINT_AHEAD }))
    return sprint.wall
end

local enemies = { at = -math.huge, near = false }

local function enemy_close(ctx, target, range)
    if ctx.now - enemies.at >= SPRINT_LOOK_MS or enemies.range ~= range or not enemies.target or dist(enemies.target, target) > 5 then
        enemies = { at = ctx.now, range = range, target = {x=target.x,y=target.y}, near = look_for_enemies(ctx, target, range) }
    end
    return enemies.near
end

-- Travel rolls must have a clear full landing corridor, not merely a clear
-- path waypoint. Recovery/defensive rolls remain separately available.
local function travel_roll_clear(ctx, target, goal_cell)
    local pos = ctx.pos
    local d = dist(pos, target)
    if d < 12 then return false end
    local length = ROLL_LENGTH
    local ok, guard = pcall(core.movement.get_sprint_guard)
    if ok and type(guard) == "table" then
        if guard.roll and (guard.roll.active or not guard.roll.ready) then return false end
        if guard.script_hold or guard.sprinting then return false end
        length = math.max(length, tonumber(guard.roll_distance) or 0)
    end
    local land = {x=pos.x+(target.x-pos.x)/d*length, y=pos.y+(target.y-pos.y)/d*length}
    if goal_cell and dist(land,goal_cell)+3 >= dist(pos,goal_cell) then return false end
    if not clear_line(pos, land) or roll_leaves_fence(pos, land) then return false end
    local rows = require("snapshot").threats({range=length+25,limit=100})
    if type(rows) ~= "table" then return false end
    for _, r in ipairs(rows) do
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false then
            if not r.x or not r.y then return false end
            local ux, uy = (land.x-pos.x)/length, (land.y-pos.y)/length
            local along = math.clamp((r.x-pos.x)*ux+(r.y-pos.y)*uy,0,length)
            local closest = {x=pos.x+ux*along,y=pos.y+uy*along}
            if dist(r,closest) <= 12 then return false end
        end
    end
    local good, danger = pcall(core.nav.get_danger, land)
    if not good or (type(danger)=="table" and danger.in_danger) then return false end
    return true
end

local function sprint_step(ctx, pos, target, cell, ev, near)
    local function deferred(why)
        sprint.prime = nil
        if ctx.now-(sprint.reason_at or -math.huge)>=3000 then
            sprint.reason_at=ctx.now
            core.log("Bot: sprint deferred: "..why)
        end
        return false
    end
    if not ev.sprint_travel or type(core.input.hold_key) ~= "function" then
        Move.sprint_stop("switched off")
        return false
    end
    if ctx.bot and ctx.bot.phase=="map" and ctx.pilot and ctx.pilot.sand_active and ctx.pilot.sand_active()
        and ctx.pilot.sand_primed and not ctx.pilot.sand_primed() then
        Move.sprint_stop("waiting for Sandblast setup")
        return deferred("waiting for Sandblast setup")
    end
    if ctx.bot and ctx.bot.phase=="map" and ctx.pilot and ctx.pilot.sand_active and ctx.pilot.sand_active()
        and ctx.pilot.sand_defensive_ready and not ctx.pilot.sand_defensive_ready() then
        Move.sprint_stop("recovering defenses")
        return deferred("recovering defenses")
    end
    if fence and ctx.now - fence.at <= FENCE_LIFE_MS then
        Move.sprint_stop("boss arena")
        return false
    end
    if dist(pos, cell) < math.max(SPRINT_GOAL_GAP,(near or 4)+5) then
        Move.sprint_stop("close to the goal")
        return deferred("close to the goal")
    end
    -- A safe next waypoint is an extension of the same held sprint, not a
    -- new roll. Extend before the current endpoint moves behind the player.
    if sprint.on and sprint.leg then
        local old_distance=dist(pos,sprint.leg)
        if old_distance<SPRINT_EXTEND_AT then
            local next_leg=sprint_leg(pos,SPRINT_EXTEND_MIN,sprint.direction,sprint.mode=="wasd" and 0.94 or 0.85)
            if next_leg and dist(pos,next_leg)>old_distance+9 then
                sprint.leg={x=next_leg.x,y=next_leg.y}
                sprint.direction={x=next_leg.x-pos.x,y=next_leg.y-pos.y}
                sprint.trail=nil
            end
        end
        target=sprint.leg
    end
    local range = tonumber(ev.sprint_range) or 80
    if enemy_close(ctx, target, sprint.on and math.min(range, SPRINT_KEEP_RANGE) or range) then
        Move.sprint_stop("enemy near")
        return deferred("enemy near")
    end
    sprint.wanted_at = ctx.now
    if sprint.on then
        -- This is a straight, confirmed sprint leg. Do not allow a path
        -- waypoint behind us to steer or start a new roll mid-animation.
        if sprint.leg and (dist(pos,sprint.leg) < 7
            or (sprint.leg.x-pos.x)*sprint.direction.x + (sprint.leg.y-pos.y)*sprint.direction.y <= 0) then
            Move.sprint_stop("sprint leg complete")
            return false
        end
        -- Check the actual displacement, including the first roll. Do not
        -- issue a second roll or steer backwards to compensate for a bad start.
        local from = sprint.motion_from or sprint.from
        if from and dist(pos, from) >= 3 then
            local dx, dy = pos.x-from.x, pos.y-from.y
            local hx, hy = sprint.direction.x,sprint.direction.y
            local len = math.sqrt((dx*dx+dy*dy)*(hx*hx+hy*hy))
            if len > 0 and (dx*hx+dy*hy)/len < 0.15 then
                Move.sprint_stop("movement opposite sprint route")
                sprint.blocked_until = math.max(sprint.blocked_until, ctx.now + SPRINT_RETRY_MS)
                return false
            end
            sprint.motion_from = {x=pos.x,y=pos.y}
        end
        if sprint.seen then
            if ctx.now - sprint.seen_at > SPRINT_STEER_MS and wall_ahead(pos, target) then
                Move.sprint_stop("sharp turn")
                return false
            end
            -- Re-aim the cursor ahead without pressing the key again or
            -- issuing an independent Move action that cancels the sprint.
            if sprint.mode=="click" and ctx.now-(sprint.steer_at or 0)>=(sprint.steer_interval or 180) then
                sprint.steer_at=ctx.now
                sprint.steer_interval=math.random(165,195)
                local d=dist(pos,target)
                local aim={x=math.floor(pos.x+(target.x-pos.x)/d*math.min(d,32)+0.5),y=math.floor(pos.y+(target.y-pos.y)/d*math.min(d,32)+0.5)}
                local w=world(aim)
                local sx,sy,on
                if w then sx,sy,on=core.render.world_to_screen(w.x,w.y,w.z) end
                if sx and sy and on and clear_line(pos,aim) and core.input.mouse_move(sx,sy) then
                    sprint.steer_fails=0
                else
                    sprint.steer_fails=(sprint.steer_fails or 0)+1
                    if sprint.steer_fails>=2 then Move.sprint_stop("safe steering unavailable");return false end
                end
            end
            local left = path_left(pos)
            if sprint.path ~= path then
                sprint.path, sprint.left, sprint.check_at, sprint.check_pos = path, left, ctx.now,{x=pos.x,y=pos.y}
            elseif left and sprint.left and ctx.now - sprint.check_at >= SPRINT_CHECK_MS then
                if sprint.left - left < SPRINT_MIN_GAIN and (not sprint.check_pos or dist(pos,sprint.check_pos)<SPRINT_MIN_GAIN) then
                    core.log(string.format("Bot: sprint makes no headway: %.0f of %.0f cells left after %.1f s at %.0f,%.0f", left, sprint.left, (ctx.now - sprint.check_at) / 1000, pos.x, pos.y))
                    sprint.blocked_until = ctx.now + SPRINT_BAN_MS
                    Move.sprint_stop("not getting closer")
                    return false
                end
                sprint.left, sprint.check_at,sprint.check_pos = left, ctx.now,{x=pos.x,y=pos.y}
            end
        end
        local okS, s = pcall(core.movement.get_sprint_state)
        s = okS and type(s) == "table" and s or {}
        if s.is_sprinting then
            if not sprint.seen then sprint.seen_at = ctx.now;core.log("Bot: sprint confirmed by client") end
            sprint.seen = true
            sprint.missing_at=nil
            sprint.fails = 0
            return true
        end
        if sprint.seen and not s.blocked and s.held~=false then
            sprint.missing_at=sprint.missing_at or ctx.now
            if ctx.now-sprint.missing_at<250 then return true end
        end
        if not sprint.seen and ctx.now - sprint.started_at < (s.can_sprint and SPRINT_START_MS * 2 or SPRINT_START_MS) then
            -- Never resend the start/hold while the first roll is pending.
            return true
        end
        if not sprint.seen then
            local an = ctx.me:get_animation()
            core.log(string.format("Bot: sprint start missed: held=%s can=%s blocked=%s moved=%.0f anim=%s last=%s", tostring(s.held), tostring(s.can_sprint), tostring(s.blocked),
                sprint.from and dist(pos, sprint.from) or -1, tostring(an and an.name), tostring(Move.last_action)))
            sprint.fails = sprint.fails + 1
            if sprint.fails >= 3 then
                sprint.fails = 0
                sprint.blocked_until = ctx.now + SPRINT_RETRY_MS
            end
        end
        Move.sprint_stop(sprint.seen and "interrupted" or "did not start")
        return false
    end
    if ctx.now < sprint.blocked_until or target.via then return deferred("retry cooldown or crossing") end
    if ctx.pilot and ctx.pilot.casting and ctx.pilot.casting() then return deferred("casting") end
    local okD, guard, guard_why = pcall(core.movement.get_sprint_guard)
    if not (okD and type(guard) == "table" and guard.roll and guard.roll.ready
        and not guard.roll.active and not guard.script_hold and not guard.sprinting
        and not (guard.binding and guard.binding.down)) then
        sprint.prime = nil
        return deferred("dodge not ready or input context: "..tostring(guard_why or (not okD and guard) or "busy"))
    end
    -- Use the native sprint-capable binding (action 11), not a generic
    -- selected-skill press which can roll without setting SprintHeld.
    local binding=guard.binding
    if (guard.mode ~= "click" and guard.mode ~= "wasd") or not binding or
        type(binding.vk) ~= "number" or binding.vk < 8 or (binding.modifier and binding.modifier ~= 0) then
        sprint.prime=nil
        return deferred("no supported Dodge/Sprint key binding")
    end
    if (path_left(pos) or 0) < SPRINT_MIN_WAY then return deferred("route too short") end
    local leg = sprint_leg(pos)
    if not leg or not travel_roll_clear(ctx, leg, cell) then return deferred("no clear forward roll corridor") end
    -- Click mode aims directly down the route. WASD needs a confirmed movement
    -- direction first. Holding action 11 is the ONE dodge press; leaving it
    -- down converts that very roll into sprint, no second press or packet.
    local prime = sprint.prime
    if not prime or dist(prime.goal, cell) > 8 or dist(prime.leg, leg) > 18 then
        if guard.mode == "wasd" and not Move.issue(leg) then return false end
        sprint.prime = { at=ctx.now, from={x=pos.x,y=pos.y}, leg={x=leg.x,y=leg.y}, goal={x=cell.x,y=cell.y} }
        return true
    end
    if ctx.now - prime.at > 1250 then
        sprint.prime = nil
        sprint.blocked_until = ctx.now + SPRINT_RETRY_MS
        return deferred("forward direction could not be confirmed")
    end
    local dx,dy=pos.x-prime.from.x,pos.y-prime.from.y
    local hx,hy=prime.leg.x-prime.from.x,prime.leg.y-prime.from.y
    local step=math.sqrt(dx*dx+dy*dy)
    local len=math.sqrt(hx*hx+hy*hy)
    if guard.mode == "wasd" and (not guard.moving or step < 3) then return true end
    if guard.mode == "wasd" and (len == 0 or (dx*hx+dy*hy)/(step*len) < 0.8) then
        sprint.prime = nil
        sprint.blocked_until = ctx.now + SPRINT_RETRY_MS
        return false
    end
    -- In click mode the game aims Dodge/Sprint through the cached cursor.
    -- A Move command alone does not guarantee that cache points forward.
    if guard.mode == "click" then
        local d=dist(pos,leg)
        if d < 12 then sprint.prime=nil; return false end
        local aim={x=math.floor(pos.x+(leg.x-pos.x)/d*math.min(d,26)+0.5),y=math.floor(pos.y+(leg.y-pos.y)/d*math.min(d,26)+0.5)}
        local cursor=core.input.get_cursor_world()
        local grid=cursor and cursor.grid
        local aligned=false
        if grid then
            local ax,ay=grid.x-pos.x,grid.y-pos.y
            local al=math.sqrt(ax*ax+ay*ay)
            aligned=al>=8 and (ax*(leg.x-pos.x)+ay*(leg.y-pos.y))/(al*d)>=0.90
                and clear_line(pos,grid)
        end
        if not prime.aimed_at or not aligned then
            if not prime.aimed_at or ctx.now-prime.aimed_at>=150 then
                local w=world(aim)
                local sx,sy,on
                if w then sx,sy,on=core.render.world_to_screen(w.x,w.y,w.z) end
                if not (sx and sy and on and core.input.mouse_move(sx,sy)) then
                    sprint.prime=nil; sprint.blocked_until=ctx.now+SPRINT_RETRY_MS; return deferred("cursor aim refused or off-screen")
                end
                prime.aimed_at=ctx.now
                prime.aim_settle_ms=math.random(50,75)
            end
            return true
        end
        -- Allow the native cursor read to settle before pressing the key.
        if ctx.now-prime.aimed_at < (prime.aim_settle_ms or 50) then return true end
    end
    local input=core.input.get_state()
    if not input.game_focused or input.paused or input.ui_waits or input.ui_pointer then
        sprint.prime=nil; return deferred("game not focused or UI owns input")
    end
    sprint.prime = nil
    local okH, r, why = pcall(core.input.hold_key, binding.vk)
    if not (okH and r) then
        sprint.blocked_until = ctx.now + SPRINT_RETRY_MS
        return deferred("Dodge/Sprint key hold refused: "..tostring(why or r))
    end
    sprint.vk, sprint.input_epoch = binding.vk, input.epoch
    core.log("Bot: dodge/sprint key pressed once and held towards route (" .. tostring(binding.label or binding.vk) .. ")")
    sprint.on, sprint.seen, sprint.started_at = true, false, ctx.now
    sprint.from = { x = pos.x, y = pos.y }
    sprint.motion_from = {x=pos.x,y=pos.y}
    sprint.leg = {x=leg.x,y=leg.y}
    sprint.direction = { x = leg.x-pos.x, y = leg.y-pos.y }
    sprint.mode,sprint.steer_at,sprint.steer_fails,sprint.missing_at=guard.mode,ctx.now,0,nil
    sprint.steer_interval=math.random(165,195)
    sprint.path, sprint.trail, sprint.wall = nil, nil, nil
    return true
end

function Move.circle()
    return false
end

-- Independent watchdog survives repaths; requires recent movement commands.
local function stuck_watch(ctx, goal_cell, casting)
    local ev, now, pos = ctx.cfg and ctx.cfg.evade, ctx.now, ctx.pos
    if not ctx.bot or ctx.bot.phase ~= "map" or ctx.bot.holding_still or (ctx.map and ctx.map.story)
        or not ev or ev.roll_stuck == false or casting or not ctx.area or not pos then watch_reset(); return false end
    local area = ctx.area:get_id()
    if watch.area == area and watch.pause_until and now < watch.pause_until then
        Move.status = "unstuck: dodge roll"; return true
    end
    local delay = math.max(1, math.min(30, tonumber(ev.roll_stuck_after) or 5)) * 1000
    if not watch_observe(now, pos, area, now-watch.attempt <= 2000 or sprint.on, delay) then return false end
    if now - (watch.retry or -math.huge) < 1000 then return false end
    watch.retry = now
    local okA, arena = pcall(ctx.me.get_stat, ctx.me, "in_active_boss_arena")
    if okA and (arena == true or (type(arena)=="number" and arena>0)) then watch_reset(); return false end
    local okD, dr = pcall(core.movement.get_dodge_roll)
    if not okD or type(dr)~="table" or not dr.ready or not core.combat.get_context({unattended=true}) then return false end
    local dx, dy = goal_cell.x-pos.x, goal_cell.y-pos.y
    local len = math.sqrt(dx*dx+dy*dy)
    if len < 0.5 then return false end
    dx,dy=dx/len,dy/len
    local side = watch.sequence%2==0 and 1 or -1
    for _, turn in ipairs({side*90,-side*90,180,side*45,-side*45,0}) do
        local r=math.rad(turn)
        local x,y=pos.x+(dx*math.cos(r)-dy*math.sin(r))*ROLL_LENGTH,pos.y+(dx*math.sin(r)+dy*math.cos(r))*ROLL_LENGTH
        local ok,c=pcall(core.nav.find_walkable_cell,x,y,4,{reachable=true})
        if ok and c and dist(pos,c)>=10 and not roll_leaves_fence(pos,c) and (turn==0 or clear_line(pos,c)) then
            local good,g=pcall(core.nav.get_danger,{x=math.floor(c.x),y=math.floor(c.y)})
            if good and ((type(g)=="table" and g.in_danger==false) or (not ev.enabled and g==nil)) and travel_roll_clear(ctx,c) then
                local elapsed=(now-watch.anchor.since)/1000
                Move.sprint_stop("stuck recovery"); Move.stop_moving(); watch.sequence+=1
                if not Move.roll(ctx,c,ROLL_GAP_MS,true,false,true) then Move.reset(); return false end
                Move.reset(); watch.area,watch.pause_until=area,now+750
                core.log(string.format("Bot: stuck watchdog: no movement for %.1f s, dodge rolling",elapsed))
                Move.status="unstuck: dodge roll"; return true
            end
        end
    end
    return false
end

function Move.to(ctx, cell, key, opts)
    opts = opts or {}
    if not cell or not cell.x or not cell.y or math.abs(cell.x) > 100000 or math.abs(cell.y) > 100000 then
        return "fail", "bad_position"
    end
    local pos = ctx.pos
    local near = opts.near or 4
    local now = ctx.now
    if now - last_call > CALL_GAP_MS then
        anchor = nil
        stuck_level = 0
    end
    last_call = now
    if dist(pos, cell) <= near then
        Move.sprint_stop("arrived")
        watch_reset()
        Move.status = "arrived"
        if opts.circle then Move.circle(ctx, cell, near) end
        return "arrived"
    end
    if goal and goal.key == key and goal.dest and dist(goal, cell) <= REPATH_GOAL_SHIFT and dist(goal.dest, cell) > near and dist(pos, goal.dest) <= math.max(near, 6) then
        Move.sprint_stop("arrived")
        watch_reset()
        Move.status = "arrived (closest walkable spot)"
        return "arrived"
    end
    local casting = ctx.pilot.casting()
    if not opts.urgent and casting then
        Move.sprint_stop("casting")
        watch_reset()
        if anchor then anchor.at = now end
        Move.status = "waiting for the cast"
        return "moving"
    end
    -- Hold a single startup direction until the roll becomes a sprint. Do
    -- not repath, reissue Move, or start another roll in the startup window.
    if sprint.on then
        local ev = ctx.cfg and ctx.cfg.evade
        local reverse = sprint.direction and (cell.x-pos.x)*sprint.direction.x+(cell.y-pos.y)*sprint.direction.y<=0
        if not ev or casting or opts.urgent or opts.no_sprint or not goal or not path or goal.key ~= key or dist(goal,cell) > SPRINT_GOAL_SHIFT or reverse then
            Move.sprint_stop("travel goal changed")
        elseif sprint.leg then
            sprint_step(ctx,pos,sprint.leg,cell,ev,near)
        end
        Move.status = sprint.on and (sprint.seen and "sprinting" or "starting sprint") or "ending sprint"
        return "moving"
    end
    local paced = check_pace(now, pos, cell)
    if paced == "give_up" then
        Move.reset()
        return "fail", "going back and forth"
    elseif paced == "straight" then
        goal = nil
    end
    if stuck_watch(ctx, cell, casting) then return "moving" end
    -- Poll the in-flight search before replacing it for a moving target.
    if job and goal and goal.key == key and dist(goal, cell) > REPATH_GOAL_SHIFT then poll_path() end
    local sw = Move.search_watch
    if not sw or sw.key ~= key or dist(pos, sw) >= 8 or now - sw.seen > 2000 then
        sw = { key = key, x = pos.x, y = pos.y, at = now, seen = now }
        Move.search_watch = sw
    end
    sw.seen = now
    if not path and now - sw.at > 10000 then
        core.log("Bot: path search made no progress for " .. tostring(key) .. "; resetting navigation")
        Move.reset()
        return "fail", "path search timed out"
    end
    local pending_same = job and goal and goal.key == key and dist(goal, cell) <= 24
    if not pending_same and (not goal or goal.key ~= key or dist(goal, cell) > REPATH_GOAL_SHIFT or (path and select(2, segment_nearest(pos)) > REPATH_DRIFT)) then
        local rq = Move.requests
        if not rq or rq.key ~= key or now - rq.at > 5000 then
            rq = { key = key, at = now, n = 0 }
            Move.requests = rq
        end
        rq.n += 1
        if rq.n == 15 then
            core.log(string.format("Bot: path to %s asked 15 times in %.1f s: from %.0f,%.0f to %.0f,%.0f, goal %s, off the path by %s, path %s", tostring(key), (now - rq.at) / 1000,
                pos.x, pos.y, cell.x, cell.y, goal and (tostring(goal.key) .. " " .. goal.x .. "," .. goal.y) or "none",
                path and string.format("%.0f", select(2, segment_nearest(pos))) or "-",
                path and path[1] and (#path .. " cells, first " .. path[1].x .. "," .. path[1].y .. (path[1].via and " via" or "")) or "-"))
        end
        local ok, why = request_path(pos, cell, key)
        if not ok then
            Move.status = "path refused: " .. tostring(why)
            if why == "busy" or tostring(why):find("^loading") then
                Move.wait_since = Move.wait_since or now
                if now - Move.wait_since > 1500 and now - issued_at > IDLE_REISSUE_MS and clear_line(pos, cell) then
                    Move.issue(cell)
                    issued_at = now
                    Move.status = "walking directly (" .. tostring(why) .. ")"
                end
                return "moving"
            end
            if tostring(why):find("goal_not_walkable", 1, true) and dist(pos, cell) <= 40 then
                Move.status = "arrived (target stands on unwalkable ground)"
                return "arrived"
            end
            return "fail", tostring(why)
        end
    end
    if job then poll_path() end
    if goal and goal.failed then
        local why = goal.failed
        goal = nil
        return "fail", "no path (" .. tostring(why) .. ")"
    end
    if not path then
        if anchor then anchor.at = now end
        Move.wait_since = Move.wait_since or now
        if goal and goal.around and now - Move.wait_since > WALL_SEARCH_MS then
            walls.list = {}
            core.log("Bot: the search for a way around takes too long, trying straight on again")
            request_path(pos, goal, goal.key, true)
            Move.wait_since = now
            return "moving"
        end
        if now - Move.wait_since > 8000 then
            Move.reset()
            Move.wait_since = nil
            return "fail", "path search timed out"
        end
        Move.status = "searching a path"
        if sprint.on and now - Move.wait_since < SPRINT_SEARCH_MS then sprint.wanted_at = now end
        if now - Move.wait_since > 1500 and sync_path(pos) then
            Move.wait_since = nil
            return "moving"
        end
        if now - Move.wait_since > 1500 and not (goal and goal.around) and now - issued_at > IDLE_REISSUE_MS and clear_line(pos, cell) then
            Move.issue(cell)
            issued_at = now
            Move.status = "walking directly while the path search runs"
        end
        return "moving"
    end
    Move.wait_since = nil
    Move.search_watch = nil
    local stuck = check_creep(ctx, now, pos, cell, key) or check_stuck(now, pos)
    if stuck == "stuck" then
        Move.reset()
        return "fail", "stuck"
    end
    if not path then return "moving" end
    local target = lookahead(pos, Move.sprinting() and SPRINT_LOOKAHEAD or nil)
    if target.via then Move.sprint_stop("crossing ahead") end
    if target.via and target.via_kind == "plugin" and dist(pos, target) < 8 then
        local l = target.lands or target
        if dist(pos, l) < 6 then
            goal = nil
            path = nil
            return "moving"
        end
        if now - issued_at > IDLE_REISSUE_MS then
            Move.issue(l)
            issued_at = now
        end
        if Move.at_seam(l) then
            if not Move.seam_since or now - Move.seam_seen > 1000 then Move.seam_since = now end
            Move.seam_seen = now
            if now - Move.seam_since > SEAM_ROLL_MS then Move.roll(ctx, l) end
            Move.status = "walking across the thin line"
            return "moving"
        end
        Move.status = "walking through the door"
        return "moving"
    end
    if target.via and dist(pos, target) < 8 then
        if Move.crossing_blocked(target, now) then
            Move.reset(); return "fail", "no path (recent crossing cooldown; reroute)"
        end
        local e = target.via_id and core.object_manager.get_entity(target.via_id) or nil
        if not e then
            local best, bd = nil, LINK_SEARCH
            local near = {}
            for _, c in ipairs(core.object_manager.get_entities({ max_distance = LINK_SEARCH + 8 }) or {}) do
                local k = c:get_kind()
                if k == "transition" or k == "portal" or k == "other" then
                    local p = c:get_position()
                    local okT, at = pcall(c.get_area_transition, c)
                    if p and (k == "transition" or (okT and at)) then
                        local d = dist(p, target)
                        near[#near + 1] = string.format("%s %.0f cells", tostring(c:get_path()):match("([^/]+)$") or "?", d)
                        if d < bd then best, bd = c, d end
                    end
                end
            end
            e = best
            if ctx.log_once then
                ctx.log_once("link " .. math.floor(target.x) .. "," .. math.floor(target.y), string.format("Bot: crossing at %.0f,%.0f (%s) has %s, taking %s", target.x, target.y, tostring(target.via_kind), #near > 0 and table.concat(near, ", ") or "nothing to click near it", e and string.format("the one %.0f cells away", bd) or "none"))
            end
        end
        if not e and now - (Move.link_at or -math.huge) > 1200 then
            Move.link_at = now
            if not link_used("cell:" .. math.floor(target.x) .. "," .. math.floor(target.y), target, now) then
                core.log("Bot: nothing to use at the crossing " .. math.floor(target.x) .. "," .. math.floor(target.y) .. ", going another way")
                Move.reset()
                return "fail", "the portal does not work"
            end
        end
        if e then watch_reset() end
        if e and now - (Move.link_at or -math.huge) > 1200 then
            Move.link_at = now
            if not link_used(e:get_id(), target, now) then
                core.log("Bot: " .. tostring(e:get_path()) .. " leads nowhere right now, going another way")
                Move.reset()
                return "fail", "the portal does not work"
            end
            local c = Move.context()
            if c then
                local r = core.combat.interact(e, c, { queued = true })
                if r then Move.note_crossing(target, now) end
                if r and r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
            end
            core.log(string.format("Bot: using %s %s at %.0f,%.0f towards %.0f,%.0f (%s)", tostring(target.via_kind or "link"), tostring(e:get_path()), pos.x, pos.y, cell.x, cell.y, tostring(key)))
        end
        Move.status = e and "taking the stairs" or "walking onto the link"
        if not e then Move.issue(target) end
        return "moving"
    end
    local ev = ctx.cfg and ctx.cfg.evade
    if now < (sprint.settle_until or 0) or now < (Move.travel_roll_until or 0) then
        Move.status = "settling travel movement"
        return "moving"
    end
    if not opts.urgent and not opts.no_sprint and not sprint.on and not sprint.prime and not target.via
        and ctx.pilot and ctx.pilot.travel_dash and dist(pos,cell)>25 then
        local dash=lookahead(pos,35)
        if dash and not dash.via and dist(pos,dash)>=22 and dist(pos,dash)<=45
            and clear_line(pos,dash) and not roll_leaves_fence(pos,dash) and dist(dash,cell)+4<dist(pos,cell) then
            local threats=require("snapshot").threats({range=22,limit=30})
            local good,danger=pcall(core.nav.get_danger,dash)
            if type(threats)=="table" and #threats==0 and good and (type(danger)~="table" or not danger.in_danger)
                and ctx.pilot.travel_dash(ctx,dash) then
                Move.travel_roll_until=now+700
                Move.status="Rending Dash mobility"
                return "moving"
            end
        end
    end
    local sprinting = not opts.urgent and not opts.no_sprint and ev ~= nil and sprint_step(ctx, pos, target, cell, ev, near)
    if sprinting and sprint.prime and not sprint.on then
        Move.status = "aligning sprint direction"
        return "moving"
    end
    if sprint.on and not sprinting then
        Move.status = "ending sprint"
        return "moving"
    end
    if sprint.on and not sprint.seen then
        Move.status = "starting sprint"
        return "moving"
    end
    if now < (sprint.settle_until or 0) then return "moving" end
    if sprinting and sprint.direction then
        local dx,dy = target.x-pos.x,target.y-pos.y
        if dx*sprint.direction.x+dy*sprint.direction.y <= 0 then
            Move.sprint_stop("reverse waypoint")
            Move.reset()
            return "moving"
        end
        sprint.direction = {x=dx,y=dy}
    end
    if ev and not sprinting and not sprint.on and now >= sprint.blocked_until and ev.roll_travel and not (ctx.pilot and ctx.pilot.sand_unbuffed and ctx.pilot.sand_unbuffed()) and not target.via and dist(pos, target) > 12 and dist(pos, cell) > 25 and not (ctx.pilot and ctx.pilot.casting and ctx.pilot.casting()) then
        local okD, dr = pcall(core.movement.get_dodge_roll)
        if okD and type(dr) == "table" and dr.ready and travel_roll_clear(ctx, target, cell) and Move.roll(ctx, target, 1000, true, false, true) then
            Move.travel_roll_until = now + 650
            Move.status = "dodge rolling"
            return "moving"
        end
    end
    local moving = last_pos ~= nil and dist(pos, last_pos) > 0.15
    last_pos = { x = pos.x, y = pos.y }
    local to_goal = dist(pos, cell)
    if not rolls or rolls.key ~= key or dist(rolls.cell, cell) > NEW_LEG or (rolls.pos and dist(rolls.pos, pos) > NEW_LEG) then
        rolls = { key = key, n = 0, best = to_goal, cell = { x = cell.x, y = cell.y } }
    end
    if to_goal < rolls.best - 6 then
        rolls.best = to_goal
        rolls.n = 0
    end
    if not sprinting and not sprint.on and anchor and dist(pos, anchor) < STUCK_CELLS and now - anchor.at >= ROLL_AFTER_MS and dist(pos, target) > 4 then
        if rolls.n >= 2 and to_goal < CREEP_FAR then
            core.log("Bot: rolling does not get closer to " .. tostring(key) .. ", giving up on it")
            rolls.n = 0
            Move.reset()
            return "fail", "stuck (rolling did not help)"
        end
        if rolls.n < 2 and travel_roll_clear(ctx, target) and Move.roll(ctx, target, nil, false, false, true) then
            rolls.n = rolls.n + 1
            rolls.pos = { x = pos.x, y = pos.y }
            Move.status = "dodge rolling through"
            return "moving"
        end
    end
    local need = not waypoint
        or dist(target, waypoint) > REACHED_WAYPOINT
        or dist(pos, waypoint) < REACHED_WAYPOINT
        or (not moving and now - issued_at > IDLE_REISSUE_MS)
    if need then
        local ok, why = Move.issue(target)
        if not ok then
            Move.status = "move refused: " .. tostring(why)
            return "moving"
        end
        waypoint = { x = target.x, y = target.y }
        issued_at = now
    end
    Move.status = (sprinting and "sprinting" or "moving") .. (stuck and (" (" .. stuck .. ")") or "")
    return "moving"
end

function Move.step(ctx, cell)
    local ok = Move.issue(cell)
    issued_at = ctx.now
    return ok
end

local dodge = nil

local function dodge_skill(now)
    if dodge and now - dodge.at < 30000 then return dodge.skill end
    dodge = { at = now }
    for _, sk in ipairs(require("snapshot").skills() or {}) do
        local id = tostring(sk.id or "") .. " " .. tostring(sk.name or "")
        if id:find("Dodge", 1, true) or id:find("dodge", 1, true) then
            dodge.skill = sk
            break
        end
    end
    return dodge.skill
end

function Move.roll(ctx, cell, gap, quiet, keep, directed)
    local now = ctx.now
    if sprint.on or sprint.prime then
        Move.sprint_stop("dodge requested")
        return false -- do not stack a second roll onto a held sprint key
    end
    if now - (Move.roll_at or -math.huge) < (gap or ROLL_GAP_MS) then return false end
    if roll_leaves_fence(ctx.pos, cell) then return false end
    Move.roll_at = now
    local w = world(cell)
    local c = Move.context()
    local sk = dodge_skill(now)
    if directed then
        local ok, g = pcall(core.movement.get_sprint_guard)
        if ok and type(g) == "table" and g.roll_key then sk = {skill_key = g.roll_key, instance_id = g.instance_id} end
    end
    if w and c and sk and (sk.skill_key or sk.instance_id) then
        local r, why = core.combat.use_skill(sk.skill_key or sk.instance_id, w, c, { flags = directed and 0 or 0x0400, aim = directed and "argument" or "auto" })
        if r then
            Move.track(r.ticket, "roll")
            local rid = r.instance_id or sk.instance_id or sk.skill_key
            if rid and keep then
                sprint.key = rid
            elseif rid then
                core.combat.release_skill(rid, { queued = true })
            end
            Move.roll_skill = rid
            if not quiet then core.log("Bot: dodge roll through a blockage") end
            return true
        end
        core.log("Bot: dodge roll refused: " .. tostring(why))
    end
    if directed or keep then return false end
    local r = core.movement.set_dodge_roll_state(true, { queued = true })
    if r then
        core.movement.set_dodge_roll_state(false, { queued = true })
        core.log("Bot: dodge roll (key) through a blockage")
        return true
    end
    return false
end

local doors = { at = -math.huge, links = {}, area = nil }

local function door_sides(t, p)
    for _, r in ipairs({ 6, 10, 14, 18, 24 }) do
        local by_region, count = {}, {}
        for a = 0, 345, 15 do
            local x = math.floor(p.x + math.cos(math.rad(a)) * r)
            local y = math.floor(p.y + math.sin(math.rad(a)) * r)
            local okW, w = pcall(t.is_walkable, x, y)
            if okW and w then
                local okR, reg = pcall(t.region, x, y)
                if okR and reg then
                    by_region[reg] = by_region[reg] or { x = x, y = y }
                    count[reg] = (count[reg] or 0) + 1
                end
            end
        end
        local list = {}
        for reg, n in pairs(count) do list[#list + 1] = { reg = reg, n = n } end
        if #list >= 2 then
            table.sort(list, function(u, v) return u.n > v.n end)
            return by_region[list[1].reg], by_region[list[2].reg]
        end
    end
    return nil
end

local SEAM_CELLS, SEAM_SIDE, SEAM_RADIUS, SEAM_REST_MS = 4, 6, 170, 30000

local function find_seam(t, at, mine, theirs)
    local best, top = {}, 0
    for _, dir in ipairs({ { 1, 0 }, { 0, 1 } }) do
        local dx, dy = dir[1], dir[2]
        for row = -SEAM_RADIUS, SEAM_RADIUS, 3 do
            local last, last_at = 0, 0
            for i = -SEAM_RADIUS, SEAM_RADIUS do
                local x, y = at.x + i * dx + row * dy, at.y + i * dy + row * dx
                local r = t.region(x, y)
                if r == mine or r == theirs then
                    if last ~= 0 and r ~= last and i - last_at - 1 <= SEAM_CELLS then
                        local back = i - last_at - 1 + SEAM_SIDE
                        local a, b = { x = x - back * dx, y = y - back * dy }, { x = x + SEAM_SIDE * dx, y = y + SEAM_SIDE * dy }
                        if t.region(a.x, a.y) == last and t.region(b.x, b.y) == r then
                            local free = math.min(t.clearance(a.x, a.y), t.clearance(b.x, b.y))
                            if free > top then best, top = {}, free end
                            if free == top then best[#best + 1] = { a, b } end
                        end
                    end
                    last, last_at = r, i
                elseif r ~= 0 then
                    last = 0
                end
            end
        end
    end
    return best[math.ceil(#best / 2)]
end

function Move.bridge_seam(ctx, at)
    if doors.area ~= ctx.area:get_id() then return end
    local s = doors.seam
    if s and (s.link or ctx.now - s.at < SEAM_REST_MS) then return end
    doors.seam = { at = ctx.now }
    local okT, t = pcall(ctx.area.get_terrain, ctx.area)
    if not okT or type(t) ~= "table" then return end
    at = { x = math.floor(at.x), y = math.floor(at.y) }
    local mine, theirs = t.region(math.floor(ctx.pos.x), math.floor(ctx.pos.y)), t.region(at.x, at.y)
    if mine == 0 or theirs == 0 or mine == theirs then return end
    local found = find_seam(t, at, mine, theirs)
    if not found then return end
    local a, b = found[1], found[2]
    doors.seam = { at = ctx.now, a = a, b = b, link = core.nav.add_offmesh_connection(a, b) }
    if not doors.seam.link then return end
    Move.forget_regions()
    core.log(string.format("Bot: the ground is only split by a thin line at %d,%d > %d,%d, going across there", a.x, a.y, b.x, b.y))
end

local function at_seam(l)
    local s = doors.seam
    return s ~= nil and s.link ~= nil and (dist(s.a, l) < 3 or dist(s.b, l) < 3)
end
Move.at_seam = at_seam

function Move.update_door_links(ctx)
    if ctx.now - doors.at < 1000 then return end
    doors.at = ctx.now
    local aid = ctx.area:get_id()
    if doors.area ~= aid then
        core.nav.clear_offmesh_connections()
        doors = { at = ctx.now, links = {}, area = aid }
    end
    local terrain = nil
    for _, e in ipairs(core.object_manager.get_entities({ has_type = "triggerable_blockage", max_distance = 250 }) or {}) do
        local id = e:get_id()
        local path = tostring(e:get_path() or "")
        local okB, b = pcall(e.get_blockage, e)
        local closed = okB and type(b) == "table" and b.enabled == true and not b.locked
        local d = id and doors.links[id]
        if id and closed and not d and not path:find("ForceField", 1, true) and not path:find("4_5_1/Objects/PrisonDoorClosed", 1, true) and not path:find("4_5_2/Objects/JusticeDoorLocked", 1, true) and not path:lower():find("block", 1, true) and not path:lower():find("secret", 1, true) and not path:find("BossExit", 1, true) and not path:find("/Chests/", 1, true) then
            if terrain == nil then
                local okT, t = pcall(ctx.area.get_terrain, ctx.area)
                terrain = okT and type(t) == "table" and t.region and t or false
            end
            local p = e:get_position()
            local a, c = nil, nil
            if terrain and p then a, c = door_sides(terrain, p) end
            d = { x = p and p.x or 0, y = p and p.y or 0, bad = not a }
            if a then
                d.link = core.nav.add_offmesh_connection({ x = a.x, y = a.y }, { x = c.x, y = c.y })
                if d.link then core.log("Bot: path link through the closed door " .. path) end
            end
            doors.links[id] = d
        elseif id and d and d.link then
            if not closed then
                core.nav.remove_offmesh_connection(d.link)
                d.link = nil
            elseif dist(ctx.pos, d) < 14 then
                d.near_since = d.near_since or ctx.now
                if ctx.now - d.near_since > 6000 then
                    core.nav.remove_offmesh_connection(d.link)
                    d.link, d.bad = nil, true
                    core.log("Bot: the door " .. path .. " did not open, no path through it")
                end
            else
                d.near_since = nil
            end
        end
    end
end

function Move.stop_roll()
    if Move.roll_skill then pcall(core.combat.release_skill, Move.roll_skill, { queued = true }) end
    pcall(core.movement.set_dodge_roll_state, false)
end

function Move.urgent(ctx, cell)
    Move.sprint_stop("urgent movement")
    cell = inside_fence(cell)
    local w = world(cell)
    if not w then return false end
    local keep = {}
    for _, t in ipairs(tracked) do
        if t.label ~= "move" then keep[#keep + 1] = t end
    end
    tracked = keep
    local c = Move.context()
    if c then
        local r = core.combat.move_to(w, c, { flags = 0x400 })
        if r then
            Move.track(r.ticket, "move")
            issued_at = ctx.now
            waypoint = nil
            return true
        end
    end
    return Move.issue(cell)
end

return Move
