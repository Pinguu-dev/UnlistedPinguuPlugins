local Move = {}

local LOOKAHEAD = 18
local REACHED_WAYPOINT = 7
local REPATH_GOAL_SHIFT = 6
local REPATH_DRIFT = 25
local STUCK_MS = 2000
local STUCK_CELLS = 3
local IDLE_REISSUE_MS = 400
local SIDESTEP = 12
local ROLL_AFTER_MS = 700
local ROLL_GAP_MS = 1200

local goal = nil
local path = nil
local job = nil
local waypoint = nil
local ticket = nil
local issued_at = -math.huge
local anchor = nil
local stuck_level = 0
local last_pos = nil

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

local function note_refusal(why)
    Move.native_why = tostring(why)
    if Move.native_why:find("ui_open", 1, true) and core.get_update_time() - closed_at > 1000 then
        closed_at = core.get_update_time()
        core.game_ui.close_panels()
    end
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
    for _, sk in ipairs(core.skill_book.get_skills() or {}) do
        if tostring(sk.id or ""):lower() == "move" then return sk.skill_key or sk.instance_id end
    end
    return nil
end

function Move.release_all()
    pcall(core.combat.cancel_actions)
    tracked = {}
    local key = move_skill_key()
    if key then core.combat.release_skill(key, { queued = true }) end
end

function Move.reset()
    Move.move_logged = false
    if job then pcall(job.cancel, job) end
    goal, path, job, waypoint, ticket = nil, nil, nil, nil, nil
    issued_at = -math.huge
    anchor, stuck_level, last_pos = nil, 0, nil
    Move.path = nil
    Move.status = "idle"
end

local function world(cell)
    return core.nav.grid_to_world(cell.x, cell.y)
end

function Move.issue(cell)
    local w = world(cell)
    if not w then return false, "no_world_point" end
    for _, t in ipairs(tracked) do
        if t.label == "move" then return true end
    end
    local ctx, cwhy = core.combat.get_context({ unattended = true })
    if ctx then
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
    return ok, why
end

local function request_path(from, to, key)
    local dest = core.nav.find_walkable_cell(to.x, to.y, 20, { reachable = true }) or to
    local opts = { replaces = job }
    if Move.avoid_danger then opts.avoid_danger = { cost = 3000 } end
    local j, why = core.nav.find_way_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, opts)
    if not j and opts.avoid_danger then
        opts.avoid_danger = nil
        j, why = core.nav.find_way_job({ x = from.x, y = from.y }, { x = dest.x, y = dest.y }, opts)
    end
    if not j then
        goal = nil
        return false, why
    end
    job = j
    goal = { x = to.x, y = to.y, key = key, from = { x = from.x, y = from.y }, dest = dest }
    path, waypoint = nil, nil
    return true
end

local function poll_path()
    if not job then return end
    local res, why = job:poll()
    if type(res) == "table" and res.legs then
        local cells = {}
        for _, leg in ipairs(res.legs) do
            for _, c in ipairs(leg.path or {}) do cells[#cells + 1] = { x = c.x, y = c.y } end
            if leg.via then
                cells[#cells + 1] = { x = leg.via.x, y = leg.via.y, via = true, via_id = leg.via.entity_id, via_kind = leg.via.kind, lands = leg.via.lands }
            end
        end
        job = nil
        if #cells == 0 then
            path = nil
            goal.failed = "empty_path"
            return
        end
        path = cells
        Move.path = cells
        Move.progress = 1
    elseif why and why ~= "pending" then
        job = nil
        path = nil
        Move.status = "no path: " .. tostring(why)
        goal.failed = why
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

local function lookahead(pos)
    local start = segment_nearest(pos)
    for i = start, #path do
        if path[i].via then return path[i] end
        if dist(pos, path[i]) >= LOOKAHEAD then return path[i] end
    end
    return path[#path]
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

function Move.to(ctx, cell, key, opts)
    opts = opts or {}
    local pos = ctx.pos
    local near = opts.near or 4
    local now = ctx.now
    if dist(pos, cell) <= near then
        Move.status = "arrived"
        return "arrived"
    end
    if not opts.urgent and ctx.pilot.casting() then
        if anchor then anchor.at = now end
        Move.status = "waiting for the cast"
        return "moving"
    end
    if not goal or goal.key ~= key or dist(goal, cell) > REPATH_GOAL_SHIFT or (path and select(2, segment_nearest(pos)) > REPATH_DRIFT) then
        local ok, why = request_path(pos, cell, key)
        if not ok then
            Move.status = "path refused: " .. tostring(why)
            if why == "busy" or tostring(why):find("^loading") then
                Move.wait_since = Move.wait_since or now
                if now - Move.wait_since > 1500 and now - issued_at > IDLE_REISSUE_MS then
                    Move.issue(cell)
                    issued_at = now
                    Move.status = "walking directly (" .. tostring(why) .. ")"
                end
                return "moving"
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
        Move.wait_since = Move.wait_since or now
        Move.status = "searching a path"
        if now - Move.wait_since > 1500 and now - issued_at > IDLE_REISSUE_MS then
            Move.issue(cell)
            issued_at = now
            Move.status = "walking directly while the path search runs"
        end
        return "moving"
    end
    Move.wait_since = nil
    local stuck = check_stuck(now, pos)
    if stuck == "stuck" then
        Move.reset()
        return "fail", "stuck"
    end
    if not path then return "moving" end
    local target = lookahead(pos)
    if target.via and dist(pos, target) < 8 then
        local e = target.via_id and core.object_manager.get_entity(target.via_id) or nil
        if not e then
            local best, bd = nil, 14
            for _, c in ipairs(core.object_manager.get_entities({ max_distance = 30 }) or {}) do
                local k = c:get_kind()
                if k == "transition" or k == "portal" or k == "other" then
                    local p = c:get_position()
                    local okT, at = pcall(c.get_area_transition, c)
                    if p and (k == "transition" or (okT and at)) then
                        local d = dist(p, target)
                        if d < bd then best, bd = c, d end
                    end
                end
            end
            e = best
        end
        if e and now - (Move.link_at or -math.huge) > 1200 then
            Move.link_at = now
            local c = core.combat.get_context({ unattended = true })
            if c then
                local r = core.combat.interact(e, c, { queued = true })
                if r and r.instance_id then core.combat.release_skill(r.instance_id, { queued = true }) end
            end
            core.log("Bot: using " .. tostring(target.via_kind or "link") .. " " .. tostring(e:get_path()))
        end
        Move.status = e and "taking the stairs" or "walking onto the link"
        if not e then Move.issue(target) end
        return "moving"
    end
    local moving = last_pos ~= nil and dist(pos, last_pos) > 0.15
    last_pos = { x = pos.x, y = pos.y }
    if anchor and dist(pos, anchor) < STUCK_CELLS and now - anchor.at >= ROLL_AFTER_MS and dist(pos, target) > 4 then
        if Move.roll(ctx, target) then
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
    Move.status = "moving" .. (stuck and (" (" .. stuck .. ")") or "")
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
    for _, sk in ipairs(core.skill_book.get_skills() or {}) do
        local id = tostring(sk.id or "") .. " " .. tostring(sk.name or "")
        if id:find("Dodge", 1, true) or id:find("dodge", 1, true) then
            dodge.skill = sk
            break
        end
    end
    return dodge.skill
end

function Move.roll(ctx, cell)
    local now = ctx.now
    if now - (Move.roll_at or -math.huge) < ROLL_GAP_MS then return false end
    Move.roll_at = now
    local w = world(cell)
    local c = core.combat.get_context({ unattended = true })
    local sk = dodge_skill(now)
    if w and c and sk and (sk.skill_key or sk.instance_id) then
        local r, why = core.combat.use_skill(sk.skill_key or sk.instance_id, w, c, { flags = 0x0400 })
        if r then
            Move.track(r.ticket, "roll")
            core.log("Bot: dodge roll through a blockage")
            return true
        end
        core.log("Bot: dodge roll refused: " .. tostring(why))
    end
    local r = core.movement.set_dodge_roll_state(true, { queued = true })
    if r then
        core.movement.set_dodge_roll_state(false, { queued = true })
        core.log("Bot: dodge roll (key) through a blockage")
        return true
    end
    return false
end

function Move.urgent(ctx, cell)
    local w = world(cell)
    if not w then return false end
    local keep = {}
    for _, t in ipairs(tracked) do
        if t.label ~= "move" then keep[#keep + 1] = t end
    end
    tracked = keep
    local c = core.combat.get_context({ unattended = true })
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
