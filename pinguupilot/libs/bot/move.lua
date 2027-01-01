local Blink = require("blink")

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
local RECOVERY_ROLL_MS = 120
local resting_since = nil
local ROLL_GAP_MS = 1200
local WALL_MARGIN = 5
local ROUTE_MARGIN, ROUTE_REST_MS = 8, 15000
local DANGER_COST = 50
local GOAL_SLACK, GOAL_SLACK_MAX = 0.1, 40
local KEEP_NEAR, KEEP_MS = 60, 2500
local REPLAN_GAP_MS, DANGER_GAP_MS, LOOK_MS = 1000, 2000, 500
local END_LEFT = 40
local STALE_TRIES = 3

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

local LET_GO_MS = 2000
local ENDED = { failed = true, cancelled = true, arrived = true, releasing = true }
local keyups, orphans = {}, {}

local function send_keyup(key)
    local u = keyups[key]
    local r = core.combat.release_skill(key, { queued = true })
    if r and not r.ticket then
        keyups[key] = nil
    else
        u.ticket = r and r.ticket or nil
    end
end

local function key_up(key)
    keyups[key] = { till = core.get_update_time() + LET_GO_MS }
    send_keyup(key)
end

local function let_go(handle)
    if core.movement.release_request(handle) then return true end
    local r = core.movement.get_request(handle)
    return not r or ENDED[r.state] == true
end

local function retry_releases()
    local now = core.get_update_time()
    for key, u in pairs(keyups) do
        local done, why = nil, nil
        if u.ticket then done, why = core.combat.poll_action(u.ticket) end
        if done or now > u.till then
            keyups[key] = nil
        elseif why ~= "pending" then
            send_keyup(key)
        end
    end
    for handle, till in pairs(orphans) do
        if let_go(handle) or now > till then orphans[handle] = nil end
    end
end

function Move.poll_tracked()
    retry_releases()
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

local MODE_MS = 1000
local request = nil
local input_mode = { at = -math.huge, value = nil }

local function mode_now()
    local now = core.get_update_time()
    if now - input_mode.at >= MODE_MS then
        local ok, m = pcall(core.movement.get_input_mode)
        input_mode.at, input_mode.value = now, ok and type(m) == "table" and m.mode or nil
    end
    return input_mode.value
end

local function release_request()
    local handle = request
    request = nil
    if not handle or let_go(handle) then return true end
    orphans[handle] = core.get_update_time() + LET_GO_MS
    return false
end

local function steer(w, c)
    if not request then return false end
    local r = core.movement.update_request(request, w, c)
    if not r then
        release_request()
        return false
    end
    if not ENDED[r.state] then return true end
    request = nil
    return false
end

local function refused_row(r, why)
    if r and (r.state == "failed" or r.state == "cancelled") then return nil, r.reason or r.state end
    return r, why
end

function Move.stop_moving()
    Move.ordered = nil
    release_request()
    local keep = {}
    for _, t in ipairs(tracked) do
        if t.label ~= "move" then keep[#keep + 1] = t end
    end
    tracked = keep
    goal, path, waypoint = nil, nil, nil
    local key = move_skill_key()
    if key then core.combat.release_skill(key, { queued = true }) end
end

function Move.release_all()
    if Move.sprint_stop then Move.sprint_stop("stopped") end
    pcall(core.combat.cancel_actions)
    release_request()
    tracked = {}
    local key = move_skill_key()
    if key then core.combat.release_skill(key, { queued = true }) end
end

function Move.reset(keep_job)
    Move.ordered = nil
    Move.move_logged = false
    if job and not keep_job then pcall(job.cancel, job) end
    goal, path, job, waypoint, ticket = nil, nil, nil, nil, nil
    Move.wait_since = nil
    issued_at = -math.huge
    anchor, stuck_level, last_pos = nil, 0, nil
    Move.path = nil
    Move.status = "idle"
end

local function world(cell)
    return core.nav.grid_to_world(cell.x, cell.y)
end

local function world_of(cell)
    return core.nav.grid_to_world(math.floor(cell.x), math.floor(cell.y))
end

local FENCE_LIFE_MS = 400
local ROLL_LENGTH = 46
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

Move.guard = nil
Move.dodging = false

local function guarded(cell)
    if Move.dodging or not Move.guard or Move.guard(cell) then
        Move.ordered = { x = cell.x, y = cell.y }
        return false
    end
    if anchor then anchor.at = core.get_update_time() end
    return true
end

function Move.issue(cell)
    if guarded(cell) then return false, "waiting for a hit" end
    cell = inside_fence(cell)
    local w = world(cell)
    if not w then return false, "no_world_point" end
    for _, t in ipairs(tracked) do
        if t.label == "move" then return true end
    end
    local ctx, cwhy = Move.context()
    if ctx then
        if not Move.move_logged then
            Move.move_logged = true
            core.log(string.format("Bot: sending move_to (%.0f, %.0f, %.0f)", w.x, w.y, w.z or 0))
        end
        local r, why = refused_row(core.combat.move_to(w, ctx))
        if r then
            ticket = r.ticket
            request = r.handle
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
    return ok, why
end

local SHUT_REGION_MS = 30000
local SEARCH_BUDGET_MS = 20
local shut_regions = {}
local searches = { ms = 0, n = 0, logged = -math.huge }
local SPOT_KEEP_MS = 700
local SPOT_COST_FACTOR, SPOT_KEEP_MAX_MS = 40, 10000
local GOAL_RANGES = { 20, 45, 90, 150, 250 }
local GOAL_BUDGET_MS = 150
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
    if known and started - known.at < known.keep then return known.cell end
    if not force and searches.ms > SEARCH_BUDGET_MS then return nil, "later" end
    local cell = search(x, y, range)
    local now = core.get_update_time()
    if not known then spots_n += 1 end
    if spots_n > SPOTS_MAX then spots, spots_n = {}, 1 end
    spots[id] = { at = now, cell = cell, keep = math.clamp((now - started) * SPOT_COST_FACTOR, SPOT_KEEP_MS, SPOT_KEEP_MAX_MS) }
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

function Move.links_work()
    return dead_links() == nil
end

local SHUT_RADIUS, SHUT_MAX, SHUT_IGNORE_MS = 14, 60, 60000
local shut = { list = {}, seen = {}, ignore_until = -math.huge }

local function note_shut_thing(e, id, enabled, usable_link)
    shut.seen[id] = true
    local old = shut.list[id]
    if not enabled or usable_link then
        shut.list[id] = nil
    elseif not old and not tostring(e:get_path()):find("Smashable", 1, true) then
        local p = e:get_position()
        if p then
            shut.list[id] = { x = math.floor(p.x), y = math.floor(p.y) }
            core.log(string.format("Bot: remembering a closed %s at %.0f,%.0f", tostring(e:get_path()):match("([^/]+)$") or "door", p.x, p.y))
        end
    end
end

local function shut_away(from, dest, out)
    if core.get_update_time() < shut.ignore_until then return out, false end
    local any = false
    for id, s in pairs(shut.list) do
        if not shut.seen[id] and dist(from, s) > SHUT_RADIUS + 4 and dist(dest, s) > SHUT_RADIUS + 4 and #(out or {}) < SHUT_MAX then
            out = out or {}
            out[#out + 1] = { x = s.x, y = s.y, radius = SHUT_RADIUS }
            any = true
        end
    end
    return out, any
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

local PACE_MS, PACE_WALKED = 15000, 400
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
    if now - pace.at < PACE_MS or pace.walked < PACE_WALKED then return nil end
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

local function goal_spot(to)
    local started = core.get_update_time()
    for _, range in ipairs(GOAL_RANGES) do
        local cell = Move.spot(to.x, to.y, range, true)
        if cell then return cell end
        if core.get_update_time() - started > GOAL_BUDGET_MS then break end
    end
    return core.nav.find_walkable_cell(to.x, to.y, 30) or to
end

local no_route_until = -math.huge
local no_hop_until = -math.huge
local HOP_SEARCH_MS, HOP_REST_MS = 3000, 15000
local tally = { asked = {}, turned = 0, kept = 0 }

local function same_ground(a, b)
    local r = Move.region and Move.region(a)
    return r ~= nil and r ~= 0 and r == Move.region(b)
end

local COMPARED = { moved = true, drift = true, danger = true }

local function request_path(from, to, key, plain, reason)
    local started = core.get_update_time()
    if pace then pace.ways += 1 end
    reason = reason or "stuck"
    tally.asked[reason] = (tally.asked[reason] or 0) + 1
    local old = goal and path and dist(goal, to) <= KEEP_NEAR and path or nil
    from = core.nav.find_walkable_cell(from.x, from.y, 10) or from
    local dest = goal_spot(to)
    local okH, hop = true, nil
    if started >= no_hop_until then okH, hop = pcall(Stairs.next, from, dest, dead_links()) end
    if not okH then
        core.log("Bot: stairs not readable: " .. tostring(hop))
        hop = nil
    end
    if hop then
        local hj = nil
        if dist(from, hop) >= HOP_REACHED then
            hj = core.nav.find_path_job({ x = from.x, y = from.y }, { x = hop.x, y = hop.y }, { replaces = job, soft_margin = WALL_MARGIN, avoid_danger = avoiding() and { cost = DANGER_COST } or nil })
            hop = hj and hop
        elseif job then
            pcall(job.cancel, job)
        end
        if hop then
            job = hj
            if not goal or goal.key ~= key then Move.wait_since = nil end
            goal = { x = to.x, y = to.y, key = key, from = { x = from.x, y = from.y }, dest = dest, hop = hop, sync_tried = true, asked_at = started, reason = reason }
            waypoint = nil
            path = not hj and { hop_cell(hop) } or old
            if not hj then
                Move.path = path
                Move.progress = 1
            end
            return true
        end
    end
    local opts = { replaces = job, soft_margin = WALL_MARGIN, blocked = dead_links() }
    if stuck_level > 0 and not plain then opts.live_blockers = true end
    if avoiding() then opts.avoid_danger = { cost = DANGER_COST } end
    local kept = false
    if not plain then opts.blocked, kept = shut_away(from, dest, opts.blocked) end
    local around = not plain and walls_between(from, dest)
    local j, why
    if around then
        j, why = core.nav.find_path_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, { replaces = job, soft_margin = WALL_MARGIN, blocked = around, avoid_danger = opts.avoid_danger, max_expanded = 400000 })
        around = j ~= nil
    end
    local route = false
    if not j and not plain and started >= no_route_until and same_ground(from, dest) then
        j = core.nav.find_route_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, { replaces = job, margin = ROUTE_MARGIN, blocked = opts.blocked, live_blockers = opts.live_blockers, avoid_danger = opts.avoid_danger })
        route = j ~= nil
    end
    if not j then j, why = core.nav.find_way_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, opts) end
    if not j and opts.avoid_danger then
        opts.avoid_danger = nil
        j, why = core.nav.find_way_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, opts)
    end
    if not j and tostring(why):find("goal_not_walkable", 1, true) then
        for _, r in ipairs({ 3, 6, 9, 12, 16, 20 }) do
            if core.get_update_time() - started > 2 * GOAL_BUDGET_MS then break end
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
        goal = nil
        local okS, sr = pcall(core.nav.is_reachable, { x = math.floor(to.x), y = math.floor(to.y) }, 20, { links = true })
        core.log(string.format("Bot: no way from %.0f,%.0f to %.0f,%.0f (tried %.0f,%.0f, reachable %s): %s", from.x, from.y, to.x, to.y, dest.x, dest.y,
            tostring(okS and sr), tostring(why)))
        return false, why
    end
    if core.get_update_time() - started > GOAL_BUDGET_MS then
        core.log(string.format("Bot: planning the way to %.0f,%.0f took %.0f ms", to.x, to.y, core.get_update_time() - started))
    end
    job = j
    if not goal or goal.key ~= key then Move.wait_since = nil end
    goal = {
        x = to.x, y = to.y, key = key, from = { x = from.x, y = from.y }, dest = dest, live = opts.live_blockers or kept, kept = kept, around = around or nil,
        route = route, asked_at = started, reason = reason, compare = old ~= nil and COMPARED[reason] == true,
    }
    path = old
    if not old then waypoint = nil end
    return true
end

local ROUTE_STEP = 2

local function cells_of(res)
    local cells = {}
    if not res.legs then
        local prev = nil
        for _, c in ipairs(res) do
            local gap = prev and dist(prev, c) or 0
            for i = 1, math.ceil(gap / ROUTE_STEP) - 1 do
                local k = i * ROUTE_STEP / gap
                cells[#cells + 1] = { x = math.floor(prev.x + (c.x - prev.x) * k + 0.5), y = math.floor(prev.y + (c.y - prev.y) * k + 0.5) }
            end
            cells[#cells + 1] = { x = math.floor(c.x + 0.5), y = math.floor(c.y + 0.5) }
            prev = c
        end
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

local line_of = nil
local TURN_AHEAD, REJOIN = 25, 10
local TURN_GAIN, TURN_MIN = 0.75, 15
local DODGE_LOSS, DODGE_MIN = 1.5, 60

local function measure(pos, cells)
    local first, off = 1, math.huge
    for i, c in ipairs(cells) do
        if c.via then return nil end
        local d = dist(pos, c)
        if d < off then first, off = i, d end
    end
    local left, ahead = off, nil
    for i = first, #cells - 1 do
        left += dist(cells[i], cells[i + 1])
        if not ahead and left - off >= TURN_AHEAD then ahead = cells[i + 1] end
    end
    return { left = left, off = off, near = cells[first], ahead = ahead or cells[#cells], last = cells[#cells] }
end

local function turns_back(pos, a, b)
    return (a.ahead.x - pos.x) * (b.ahead.x - pos.x) + (a.ahead.y - pos.y) * (b.ahead.y - pos.y) < 0
end

local function stays_on(pos, cells)
    local a, b = measure(pos, path), measure(pos, cells)
    if not a or not b or not turns_back(pos, a, b) then return false end
    local joined = a.off <= REJOIN or line_of(pos, a.near)
    local rest = a.left + dist(a.last, b.last)
    if goal.compare and joined then
        if goal.reason == "danger" then
            if b.left > rest * DODGE_LOSS + DODGE_MIN then return true end
        elseif b.left >= rest * TURN_GAIN - TURN_MIN then
            return true
        end
    end
    tally.turned += 1
    return false
end

local function use_path(cells)
    job = nil
    local me = path and core.object_manager.get_local_player()
    local pos = me and me:get_position()
    if pos and stays_on(pos, cells) then
        tally.kept += 1
        goal.kept_old = true
        return
    end
    path = cells
    Move.path = cells
    Move.progress = 1
    waypoint = nil
end

function Move.report()
    local parts, total = {}, 0
    for reason, n in pairs(tally.asked) do
        parts[#parts + 1] = n .. " " .. reason
        total += n
    end
    if total > 0 then
        table.sort(parts)
        core.log(string.format("Bot: walking here: %d ways planned (%s), turned around %d times, kept its way %d times", total, table.concat(parts, ", "), tally.turned, tally.kept))
    end
    tally = { asked = {}, turned = 0, kept = 0 }
end

local SYNC_NEAR, SYNC_NEAR_MS, SYNC_FAR_MS = 200, 120, 350
local WALK_ON_MS = 100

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
        if #cells == 0 then
            job, path = nil, nil
            goal.failed = "empty_path"
            return
        end
        if goal and goal.hop then cells[#cells + 1] = hop_cell(goal.hop) end
        use_path(cells)
    elseif why and why ~= "pending" and why ~= "busy" then
        job = nil
        local w = tostring(why)
        if goal and (w == "stale" or w == "cancelled") and (goal.stale_retries or 0) < STALE_TRIES then
            local n = (goal.stale_retries or 0) + 1
            local me = core.object_manager.get_local_player()
            local ok = request_path(me and me:get_position() or goal.from or goal, goal, goal.key, nil, goal.reason)
            if ok and goal then goal.stale_retries = n end
            Move.status = "path went stale, searching again"
            return
        end
        if goal and path and (w == "stale" or w == "cancelled") then
            goal.kept_old = true
            return
        end
        if goal and goal.route then
            no_route_until = core.get_update_time() + ROUTE_REST_MS
            core.log("Bot: no walking route (" .. w .. "), using the plain search")
            if request_path(goal.from or goal, goal, goal.key, nil, goal.reason) then return end
        end
        path = nil
        if goal and goal.around and w ~= "stale" and w ~= "cancelled" then
            walls.list = {}
            core.log("Bot: there is no way around (" .. w .. "), trying straight on again")
            if request_path(goal.from or goal, goal, goal.key, true) then return end
        end
        if goal and goal.kept and w ~= "stale" and w ~= "cancelled" then shut.ignore_until = core.get_update_time() + SHUT_IGNORE_MS end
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
                goal = { x = g.x, y = g.y, key = g.key, from = { x = from.x, y = from.y }, dest = { x = dest.x, y = dest.y }, retried = true, asked_at = core.get_update_time(), reason = g.reason }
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

local AHEAD_STEP = 4

function Move.ahead(pos, limit)
    if not path or #path == 0 then return nil end
    local out = {}
    local first = segment_nearest(pos)
    if path[first].via then return out end
    local walked, since, prev = 0, 0, pos
    for i = math.min(first + 1, #path), #path do
        local c = path[i]
        if c.via then break end
        local step = dist(prev, c)
        walked, since, prev = walked + step, since + step, c
        if walked > limit then break end
        if since >= AHEAD_STEP or i == #path then
            since = 0
            out[#out + 1] = { x = c.x, y = c.y }
        end
    end
    return out
end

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
    if not creep or creep.key ~= key and dist(creep.goal, cell) > NEW_LEG or dist(pos, creep) >= CREEP_CELLS or dist(pos, cell) < CREEP_FAR or now - creep.seen > 2000 then
        creep = { key = key, goal = { x = cell.x, y = cell.y }, x = pos.x, y = pos.y, at = now, seen = now, level = 0 }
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

local SPRINT_GOAL_GAP = 30
local SPRINT_EXPIRE_MS = 150
local SPRINT_START_MS = 1500
local SPRINT_RETRY_MS = 5000
local sprint = { on = false, wanted_at = -math.huge, started_at = 0, seen = false, fails = 0, blocked_until = -math.huge, ended = nil }

local SPRINT_MIN_LEG = 35
local SPRINT_MIN_WAY = 80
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

local BLINK_GAP_MS = 350
local BLINK_LOOK_MS = 250
local BLINK_MISS = 8
local BLINK_MIN_GAIN = 25
local BLINK_TRIES = 12
local BLINK_ENEMY = 40
local BLINK_OVERSHOOT = 12
local blink_look = -math.huge

local function high_danger(cell)
    local okG, g = pcall(core.nav.get_danger, { x = math.floor(cell.x), y = math.floor(cell.y) })
    return okG and type(g) == "table" and g.high == true
end

local BLOCK_AHEAD, BLOCK_STEP = 150, 3
local DANGER_NEAR, DANGER_AHEAD, DANGER_STEP = 8, 45, 6
local look = { at = -math.huge, stamp = nil, area = nil }

local function cells_ahead(pos, limit, step, visit)
    local first = segment_nearest(pos)
    local walked, checked = 0, step
    for i = first, #path do
        local c = path[i]
        if c.via then return false end
        if i > first then
            local d = dist(path[i - 1], c)
            walked += d
            checked += d
        end
        if walked > limit then return false end
        if checked >= step then
            checked = 0
            if visit(c, walked) then return true end
        end
    end
    return false
end

local function ground_changed(ctx)
    local area = ctx.area
    if not area then return false end
    local okI, id = pcall(area.get_id, area)
    local okS, stamp = pcall(area.get_terrain_stamp, area)
    if not okI or not okS or not stamp then return false end
    local changed = look.area == id and look.stamp ~= nil and look.stamp ~= stamp
    look.area, look.stamp = id, stamp
    return changed
end

local function path_trouble(ctx, now, pos)
    if now - look.at < LOOK_MS then return nil end
    look.at = now
    if ground_changed(ctx) then
        local okT, t = pcall(ctx.area.get_terrain, ctx.area)
        if okT and type(t) == "table" and cells_ahead(pos, BLOCK_AHEAD, BLOCK_STEP, function(c) return t.is_walkable(c.x, c.y) == false end) then return "blocked" end
    end
    if avoiding() and now - goal.asked_at >= DANGER_GAP_MS
        and cells_ahead(pos, DANGER_AHEAD, DANGER_STEP, function(c, walked) return walked >= DANGER_NEAR and high_danger(c) end) then
        return "danger"
    end
    return nil
end

local function replan_reason(ctx, now, pos, cell, key)
    if not goal then return "new" end
    local slack = goal.key == key and math.clamp(dist(pos, cell) * GOAL_SLACK, REPATH_GOAL_SHIFT, GOAL_SLACK_MAX) or REPATH_GOAL_SHIFT
    if dist(goal, cell) > slack then return dist(goal, cell) <= KEEP_NEAR and "moved" or "new" end
    if not path or job or now - goal.asked_at < REPLAN_GAP_MS then return nil end
    if select(2, segment_nearest(pos)) > REPATH_DRIFT then return "drift" end
    if goal.kept_old and path_left(pos) < END_LEFT then return "end" end
    return path_trouble(ctx, now, pos)
end

local function landing(pos, toward, hop)
    local land = Blink.land(pos, toward, hop.range)
    if not land or dist(pos, land) < BLINK_OVERSHOOT or Move.fenced(land) or high_danger(land) then return nil end
    return land
end

local function follow_roll(land, c)
    waypoint = nil
    Move.ordered = { x = land.x, y = land.y }
    local w = request and world_of(land)
    if w then steer(w, c) end
end

local function send_blink(ctx, hop, land)
    local w, c = world(land), Move.context()
    if not w or not c then return false end
    local r, why = core.combat.use_skill(hop.key, w, c, { flags = Blink.FLAG })
    if not r then
        if ctx.act == nil or ctx.act.every("blink_refused", 5000, ctx.now) then core.log("Bot: Blink refused: " .. tostring(why)) end
        return false
    end
    Move.track(r.ticket, "blink")
    key_up(r.instance_id or hop.key)
    Move.roll_at, Move.roll_skill = ctx.now, r.instance_id or hop.key
    follow_roll(land, c)
    if not Move.blinked then
        Move.blinked = true
        core.log("Bot: Blink replaces the dodge roll, using it (range " .. tostring(hop.range) .. ")")
    end
    return true
end

function Move.can_roll()
    if Blink.ready() then return true end
    local ok, dr = pcall(core.movement.get_dodge_roll)
    return ok and type(dr) == "table" and dr.ready == true
end

function Move.blink_ready()
    return Blink.ready() ~= nil
end

function Move.blink_landing(pos, toward)
    local hop = Blink.ready()
    return hop and landing(pos, toward, hop) or nil
end

local function blink_along(ctx, pos, stuck_now)
    if not path or #path == 0 or ctx.now - blink_look < BLINK_LOOK_MS or ctx.now - (Move.roll_at or -math.huge) < BLINK_GAP_MS then return false end
    blink_look = ctx.now
    local hop = Blink.ready()
    if not hop then return false end
    local start = segment_nearest(pos)
    local along, prev, spots = 0, pos, {}
    for i = start, #path do
        local cell = path[i]
        if cell.via then break end
        along += dist(prev, cell)
        prev = cell
        local d = dist(pos, cell)
        if d <= hop.range + BLINK_MISS and d >= hop.range - BLINK_MISS and along >= BLINK_MIN_GAIN then spots[#spots + 1] = { cell = cell, along = along } end
    end
    local step = math.max(1, math.ceil(#spots / BLINK_TRIES))
    for i = #spots, 1, -step do
        local s = spots[i]
        local land = landing(pos, s.cell, hop)
        local miss = land and dist(land, s.cell)
        if miss and miss <= BLINK_MISS and s.along - miss >= BLINK_MIN_GAIN and (stuck_now or not Move.enemy_within(ctx, BLINK_ENEMY)) then return send_blink(ctx, hop, land) end
    end
    return false
end

local function wants_blink(ctx, ev)
    return ctx.pilot ~= nil and ctx.pilot.blink_travel ~= nil and ctx.pilot.blink_travel() == true
end

local function sprint_leg(pos)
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
        if d >= SPRINT_MIN_LEG then
            if clear_line(pos, path[i]) then best = path[i] end
            break
        end
    end
    return best
end

function Move.sprinting()
    return sprint.on and sprint.seen
end

function Move.sprint_stop(why)
    if not sprint.on then return end
    local ok, r = pcall(core.movement.set_sprint_held, false, { force = true, queued = true })
    if sprint.key then
        core.combat.release_skill(sprint.key, { queued = true })
        sprint.key = nil
    end
    if not ok or not r then return end
    sprint.on = false
    if sprint.ended ~= why then
        sprint.ended = why
        core.log("Bot: sprint ended: " .. tostring(why))
    end
end

function Move.poll_sprint(now)
    searches.ms, searches.n = 0, 0
    if sprint.on and now - sprint.wanted_at > SPRINT_EXPIRE_MS then Move.sprint_stop("not travelling") end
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
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not (r.id and ctx.bot and ctx.bot.is_ignored(r.id))
            and not (r.entity and tostring(r.entity:get_path() or ""):find("TormentedSpirits", 1, true)) and in_the_way(ctx.pos, target, r) then
            return true
        end
    end
    return false
end

function Move.enemy_within(ctx, range)
    for _, r in ipairs(require("snapshot").threats({ range = range, limit = 20 }) or {}) do
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not (r.id and ctx.bot and ctx.bot.is_ignored(r.id)) then return true end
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
    sprint.wall = turn < SPRINT_TURN and not clear_line(pos, { x = pos.x + hx * SPRINT_AHEAD, y = pos.y + hy * SPRINT_AHEAD })
    return sprint.wall
end

local enemies = { at = -math.huge, near = false }

local function enemy_close(ctx, target, range)
    if ctx.now - enemies.at >= SPRINT_LOOK_MS then enemies = { at = ctx.now, near = look_for_enemies(ctx, target, range) } end
    return enemies.near
end

local function sprint_step(ctx, pos, target, cell, ev)
    if not ev.sprint_travel or type(core.movement.set_sprint_held) ~= "function" then
        Move.sprint_stop("switched off")
        return false
    end
    if fence and ctx.now - fence.at <= FENCE_LIFE_MS then
        Move.sprint_stop("boss arena")
        return false
    end
    if dist(pos, cell) < SPRINT_GOAL_GAP then
        Move.sprint_stop("close to the goal")
        return false
    end
    local range = tonumber(ev.sprint_range) or 80
    if enemy_close(ctx, target, sprint.on and math.min(range, SPRINT_KEEP_RANGE) or range) then
        Move.sprint_stop("enemy near")
        return false
    end
    sprint.wanted_at = ctx.now
    if sprint.on then
        if sprint.seen then
            if ctx.now - sprint.seen_at > SPRINT_STEER_MS and wall_ahead(pos, target) then
                Move.sprint_stop("sharp turn")
                return false
            end
            local left = path_left(pos)
            if sprint.path ~= path then
                sprint.path, sprint.left, sprint.check_at = path, left, ctx.now
            elseif left and sprint.left and ctx.now - sprint.check_at >= SPRINT_CHECK_MS then
                if sprint.left - left < SPRINT_MIN_GAIN then
                    core.log(string.format("Bot: sprint makes no headway: %.0f of %.0f cells left after %.1f s at %.0f,%.0f", left, sprint.left, (ctx.now - sprint.check_at) / 1000, pos.x, pos.y))
                    sprint.blocked_until = ctx.now + SPRINT_BAN_MS
                    Move.sprint_stop("not getting closer")
                    return false
                end
                sprint.left, sprint.check_at = left, ctx.now
            end
        end
        local okS, s = pcall(core.movement.get_sprint_state)
        s = okS and type(s) == "table" and s or {}
        if sprint.key and s.is_sprinting then
            core.combat.release_skill(sprint.key, { queued = true })
            sprint.key = nil
        end
        if s.is_sprinting then
            if not sprint.seen then sprint.seen_at = ctx.now end
            sprint.seen = true
            sprint.fails = 0
            return true
        end
        if not sprint.seen and ctx.now - sprint.started_at < (s.can_sprint and SPRINT_START_MS * 2 or SPRINT_START_MS) then
            if s.held == false and ctx.act.every("sprint_hold", 150, ctx.now) then pcall(core.movement.set_sprint_held, true, { force = true, queued = true }) end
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
    if ctx.now < sprint.blocked_until or dist(pos, target) <= 12 then return false end
    if ctx.pilot and ctx.pilot.casting and ctx.pilot.casting() then return false end
    local okD, dr = pcall(core.movement.get_dodge_roll)
    if not (okD and type(dr) == "table" and dr.ready and clear_line(pos, target)) then return false end
    if (path_left(pos) or 0) < SPRINT_MIN_WAY then return false end
    local leg = sprint_leg(pos)
    if not leg then return false end
    if not Move.roll(ctx, leg, 350, true, true) then return false end
    local okH, r = pcall(core.movement.set_sprint_held, true, { force = true, queued = true })
    if not (okH and r) then
        if sprint.key then core.combat.release_skill(sprint.key, { queued = true }) end
        sprint.key = nil
        return true
    end
    sprint.on, sprint.seen, sprint.started_at = true, false, ctx.now
    sprint.from = { x = pos.x, y = pos.y }
    sprint.path, sprint.trail, sprint.wall = nil, nil, nil
    return true
end

function Move.circle()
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
        Move.status = "arrived"
        if opts.circle then Move.circle(ctx, cell, near) end
        return "arrived"
    end
    if goal and goal.dest and dist(goal, cell) <= REPATH_GOAL_SHIFT and dist(goal.dest, cell) > near and dist(pos, goal.dest) <= math.max(near, 6) then
        Move.status = "arrived (closest walkable spot)"
        return "arrived"
    end
    local paced = check_pace(now, pos, cell)
    if paced == "give_up" then
        Move.reset()
        return "fail", "going back and forth"
    elseif paced == "straight" then
        goal = nil
    end
    if not opts.urgent and ctx.pilot.casting() then
        if anchor then anchor.at = now end
        Move.status = "waiting for the cast"
        return "moving"
    end
    local reason = replan_reason(ctx, now, pos, cell, key)
    if not reason then
        goal.key = key
    else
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
        local ok, why = request_path(pos, cell, key, nil, reason)
        if not ok then
            Move.status = "path refused: " .. tostring(why)
            if why == "busy" or tostring(why):find("^loading") then
                Move.wait_since = Move.wait_since or now
                if now - Move.wait_since > WALK_ON_MS and now - issued_at > IDLE_REISSUE_MS and clear_line(pos, cell) then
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
    if job and path and now - goal.asked_at > (goal.around and WALL_SEARCH_MS or KEEP_MS) then
        path = nil
        Move.wait_since = goal.asked_at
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
        if goal and goal.hop and now - goal.asked_at > HOP_SEARCH_MS then
            core.log(string.format("Bot: the search from %.0f,%.0f to the stairs at %.0f,%.0f takes too long (%s), searching the whole way", pos.x, pos.y, goal.hop.x, goal.hop.y, tostring(Move.job_why)))
            no_hop_until = now + HOP_REST_MS
            local from, to = Move.wait_since, goal
            if request_path(pos, to, to.key, nil, to.reason) then
                Move.wait_since = from
                return "moving"
            end
        end
        if now - Move.wait_since > 8000 then
            Move.reset()
            Move.wait_since = nil
            return "fail", "path search timed out"
        end
        Move.status = "searching a path"
        if sprint.on and now - Move.wait_since < SPRINT_SEARCH_MS then sprint.wanted_at = now end
        if now - Move.wait_since > (dist(pos, cell) <= SYNC_NEAR and SYNC_NEAR_MS or SYNC_FAR_MS) and sync_path(pos) then
            Move.wait_since = nil
            return "moving"
        end
        if now - Move.wait_since > WALK_ON_MS and not (goal and goal.around) and now - issued_at > IDLE_REISSUE_MS and clear_line(pos, cell) then
            Move.issue(cell)
            issued_at = now
            Move.status = "walking directly while the path search runs"
        end
        return "moving"
    end
    Move.wait_since = nil
    local stuck = nil
    if job and goal.reason == "stuck" then
        if anchor then anchor.at = now end
        if creep then creep.seen = now end
    else
        stuck = check_creep(ctx, now, pos, cell, key) or check_stuck(now, pos)
    end
    if stuck == "stuck" then
        Move.reset()
        return "fail", "stuck"
    end
    if not path then return "moving" end
    local target = lookahead(pos, Move.sprinting() and SPRINT_LOOKAHEAD or nil)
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
                if r and r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
            end
            core.log(string.format("Bot: using %s %s at %.0f,%.0f towards %.0f,%.0f (%s)", tostring(target.via_kind or "link"), tostring(e:get_path()), pos.x, pos.y, cell.x, cell.y, tostring(key)))
        end
        Move.status = e and "taking the stairs" or "walking onto the link"
        if not e then Move.issue(target) end
        return "moving"
    end
    local ev = ctx.cfg and ctx.cfg.evade
    local sprinting = ev ~= nil and sprint_step(ctx, pos, target, cell, ev)
    if ev and not sprinting and wants_blink(ctx, ev) and not (ctx.pilot and ctx.pilot.casting and ctx.pilot.casting()) and blink_along(ctx, pos) then
        Move.status = "blinking"
        return "moving"
    end
    if not sprinting and ctx.pilot and ctx.pilot.can_travel and dist(pos, cell) > 20 and not (tostring(key):find("^fight") and ctx.pilot.in_reach()) and ctx.pilot.can_travel() then
        ctx.pilot.travel_along(Move.ahead(pos, 120), ctx.now)
        local with = ctx.pilot.traveling()
        if with then
            Move.status = "travelling with " .. tostring(with)
            return "moving"
        end
    end
    if ev and not sprinting and ev.shroud_travel ~= false and ctx.pilot and ctx.pilot.dash_along and not (tostring(key):find("^fight") and ctx.pilot.in_reach()) and dist(pos, cell) > 20 then
        ctx.pilot.dash_along(Move.ahead(pos, 60), ctx.now)
        if ctx.pilot.dashing() then
            Move.status = "travelling with Shroud"
            return "moving"
        end
    end
    local moving = last_pos ~= nil and dist(pos, last_pos) > 0.15
    last_pos = { x = pos.x, y = pos.y }
    local to_goal = dist(pos, cell)
    if not rolls or dist(rolls.cell, cell) > NEW_LEG or (rolls.pos and dist(rolls.pos, pos) > NEW_LEG) then
        rolls = { key = key, n = 0, best = to_goal, cell = { x = cell.x, y = cell.y } }
    end
    if to_goal < rolls.best - 6 then
        rolls.best = to_goal
        rolls.n = 0
    end
    local resting = ctx.pilot and ctx.pilot.recovering and ctx.pilot.recovering()
    resting_since = resting and (resting_since or now) or nil
    local cut = resting and now - resting_since >= RECOVERY_ROLL_MS and not ctx.pilot.in_reach() and Move.roll(ctx, target, nil, true)
    if cut then
        Move.status = "rolling out of the last attack"
        return "moving"
    end
    if anchor and dist(pos, anchor) < STUCK_CELLS and now - anchor.at >= ROLL_AFTER_MS and dist(pos, target) > 4 then
        if rolls.n >= 2 and to_goal < CREEP_FAR then
            core.log("Bot: rolling does not get closer to " .. tostring(key) .. ", giving up on it")
            rolls.n = 0
            Move.reset()
            return "fail", "stuck (rolling did not help)"
        end
        if rolls.n < 2 and (blink_along(ctx, pos, true) or Move.roll(ctx, target)) then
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
    local ok, why = Move.issue(cell)
    issued_at = ctx.now
    return ok, why
end

local DODGE_KEEP_MS, DODGE_RETRY_MS = 30000, 1000
local REFUSED_GAP_MS, REFUSED_LOG_MS = 80, 2000
local dodge = nil
local refused_logged = -math.huge

local function dodge_key(now)
    if dodge and now - dodge.at < (dodge.key and DODGE_KEEP_MS or DODGE_RETRY_MS) then return dodge.key end
    dodge = { at = now }
    for _, sk in ipairs(require("snapshot").skills() or {}) do
        if sk.id == "dodge_roll" and (sk.skill_key or sk.instance_id) then
            dodge.key = sk.skill_key or sk.instance_id
            return dodge.key
        end
    end
    local ok, g = pcall(core.movement.get_sprint_guard)
    if ok and type(g) == "table" then dodge.key = g.roll_key or g.instance_id end
    return dodge.key
end

local function roll_refused(now, why)
    Move.roll_refused_at = now
    if now - refused_logged >= REFUSED_LOG_MS then
        refused_logged = now
        core.log("Bot: dodge roll refused: " .. tostring(why))
    end
    return false, why
end

local function roll_end(pos, cell)
    local d = dist(pos, cell)
    if Move.dodging or d < 0.5 then return cell end
    return { x = pos.x + (cell.x - pos.x) / d * ROLL_LENGTH, y = pos.y + (cell.y - pos.y) / d * ROLL_LENGTH }
end

function Move.roll(ctx, cell, gap, quiet, keep)
    local now = ctx.now
    if now - (Move.roll_at or -math.huge) < (gap or ROLL_GAP_MS) then return false, "rolled just now" end
    if now - (Move.roll_refused_at or -math.huge) < REFUSED_GAP_MS then return false, "refused just now" end
    if guarded(cell) then return false, "waiting for a hit" end
    local hop = not keep and Blink.ready()
    local land = hop and landing(ctx.pos, cell, hop)
    if land and (dist(ctx.pos, cell) >= hop.range - BLINK_OVERSHOOT or dist(land, cell) <= BLINK_MISS) and send_blink(ctx, hop, land) then return true end
    if roll_leaves_fence(ctx.pos, cell) then return false, "leaves the fence" end
    local key = dodge_key(now)
    if not key then
        if quiet then return roll_refused(now, "no_dodge_skill") end
        local r, why = core.movement.set_dodge_roll_state(true, { queued = true })
        if not r then return roll_refused(now, why) end
        core.movement.set_dodge_roll_state(false, { queued = true })
        Move.roll_at = now
        core.log("Bot: dodge roll (key) through a blockage")
        return true
    end
    local w = world_of(cell)
    if not w then return roll_refused(now, "no_world_point") end
    local c, cwhy = Move.context()
    if not c then return roll_refused(now, "no context: " .. tostring(cwhy)) end
    local r, why = core.combat.use_skill(key, w, c, { flags = 0x0400 })
    if not r then
        if tostring(why):find("unknown_skill", 1, true) then dodge = nil end
        return roll_refused(now, why)
    end
    Move.roll_at = now
    Move.track(r.ticket, "roll")
    local rid = r.instance_id or key
    if keep then
        keyups[rid] = nil
        sprint.key = rid
    else
        key_up(rid)
        follow_roll(roll_end(ctx.pos, cell), c)
    end
    Move.roll_skill = rid
    if not quiet then core.log("Bot: dodge roll through a blockage") end
    return true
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
        Move.report()
        doors = { at = ctx.now, links = {}, area = aid }
        shut = { list = {}, seen = {}, ignore_until = -math.huge }
    end
    shut.seen = {}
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
        if id and okB and type(b) == "table" then note_shut_thing(e, id, b.enabled == true, doors.links[id] ~= nil and doors.links[id].link ~= nil) end
    end
end

function Move.stop_roll()
    if Move.roll_skill then pcall(core.combat.release_skill, Move.roll_skill, { queued = true }) end
    pcall(core.movement.set_dodge_roll_state, false)
end

local URGENT_DEFER_MS = 300

function Move.urgent(ctx, cell)
    if guarded(cell) then return false, "waiting for a hit" end
    cell = inside_fence(cell)
    local w = world_of(cell)
    if not w then return false, "no_world_point" end
    local keep = {}
    for _, t in ipairs(tracked) do
        if t.label ~= "move" then keep[#keep + 1] = t end
    end
    tracked = keep
    local c, why = Move.context()
    if not c then
        why = "no context: " .. tostring(why)
        note_refusal(why)
        return false, why
    end
    if not steer(w, c) then
        local r
        r, why = refused_row(core.combat.move_to(w, c, { flags = 0x400, defer_ms = mode_now() == "click" and URGENT_DEFER_MS or nil }))
        if not r then
            note_refusal(why)
            return false, why
        end
        request = r.handle
        Move.track(r.ticket, "move")
    end
    Move.native_why = nil
    issued_at = ctx.now
    waypoint = nil
    return true
end

function Move.halt(ctx)
    waypoint = nil
    if request or mode_now() == "wasd" then
        return release_request()
    end
    return Move.urgent(ctx, ctx.pos)
end

return Move
