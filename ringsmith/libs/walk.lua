local AHEAD, NEAR, CLOSE = 18, 2, 12
local STEP_MS, PANEL_MS, STUCK_MS = 350, 300, 4000
local DRIFT, MAX_REPATHS = 12, 3
local SEARCH = 400

local Walk = {}
local trip = nil

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function dist(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

function Walk.stop()
    if not trip then return end
    local moved = trip.moved
    trip = nil
    if not moved then return end
    for _, s in ipairs(call(core.skill_book.get_skills) or {}) do
        if tostring(s.id):lower() == "move" then call(core.combat.release_skill, s.skill_key or s.instance_id, { queued = true }) end
    end
end

local function closest(path, pos)
    local best, at = math.huge, 1
    for i, c in ipairs(path) do
        local d = dist(c, pos)
        if d < best then best, at = d, i end
    end
    return at, best
end

local function plan(entity, pos, goal)
    local path = call(core.nav.find_path, pos, goal)
    if type(path) ~= "table" or #path == 0 then path = call(core.nav.path_to_entity, entity, CLOSE) end
    return type(path) == "table" and #path > 0 and path or nil
end

function Walk.to(entity, now)
    local me = call(core.object_manager.get_local_player)
    local pos = me and call(me.get_position, me)
    local at = call(entity.get_position, entity)
    if not pos or not at then return "walking" end
    local point = call(entity.get_interaction_point, entity, { radius = CLOSE })
    if type(point) ~= "table" or not point.nav then point = nil end
    local goal = point and point.nav or at
    if point and point.in_range and point.sight_ok ~= false or not point and dist(pos, at) <= CLOSE or dist(pos, goal) <= NEAR then
        Walk.stop()
        return "there"
    end
    local id = call(entity.get_id, entity)
    if not trip or trip.id ~= id then trip = { id = id, repaths = 0, best = math.huge, best_at = now, issued = -math.huge } end
    local left = dist(pos, goal)
    if left < trip.best - 1 then trip.best, trip.best_at = left, now end
    if now - trip.best_at > STUCK_MS then
        trip.path, trip.best, trip.best_at = nil, math.huge, now
        trip.repaths += 1
        if trip.repaths > MAX_REPATHS then
            Walk.stop()
            return "blocked"
        end
    end
    if trip.ticket then
        local r, why = call(core.combat.poll_action, trip.ticket)
        if r or why ~= "pending" then trip.ticket = nil end
    end
    if trip.ticket or now - trip.issued < STEP_MS then return "walking" end
    local index, off = 1, 0
    if trip.path then index, off = closest(trip.path, pos) end
    if not trip.path or off > DRIFT then
        trip.path = plan(entity, pos, goal)
        trip.issued = now
        if not trip.path then return "walking" end
        index = closest(trip.path, pos)
    end
    local ctx = call(core.combat.get_context, { unattended = true })
    if not ctx then
        if now - (trip.closed or -math.huge) > PANEL_MS then
            trip.closed = now
            call(core.game_ui.close_panels)
        end
        return "walking"
    end
    local cell = trip.path[math.min(#trip.path, index + AHEAD)]
    local world = call(core.nav.grid_to_world, cell.x, cell.y)
    if not world then return "walking" end
    local r = call(core.combat.move_to, world, ctx)
    trip.issued = now
    if r then trip.ticket, trip.moved = r.ticket, true end
    return "walking"
end

function Walk.to_stash(now)
    local me = call(core.object_manager.get_local_player)
    local chest, near = nil, math.huge
    for _, e in ipairs(call(core.object_manager.get_entities, { path_contains = "Stash", max_distance = SEARCH }) or {}) do
        if not tostring(call(e.get_path, e)):find("Guild", 1, true) and call(e.is_targetable, e) ~= false then
            local d = me and call(e.distance, e, me) or 0
            if d < near then chest, near = e, d end
        end
    end
    return chest and Walk.to(chest, now) or nil
end

return Walk
