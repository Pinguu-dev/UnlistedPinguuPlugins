local Hunt = require("hunt")

local SPACING = 6
local STRAY, BEHIND, AHEAD, MOVED = 16, 4, 24, 10
local RETRY_MS, LOST_MS, REFRESH_MS, CHASE_MS = 400, 2500, 15000, 700
local BATCH = 120
local FLAT = 7

local Route = { points = {}, line = {}, at = 1, id = nil, lost = false }

local job, queued_at, wait = nil, -math.huge, 0
local draft, filled, goal = nil, 0, nil
local cell_size = nil
local gap = Hunt.gap

function Route.reset()
    if job then job:cancel() end
    Route.points, Route.line, Route.at, Route.id, Route.lost = {}, {}, 1, nil, false
    job, queued_at, wait, draft, filled, goal = nil, -math.huge, 0, nil, 0, nil
end

local function spread(path)
    local out = { { x = path[1].x, y = path[1].y } }
    local left = SPACING
    for i = 2, #path do
        local a, b = path[i - 1], path[i]
        local len = gap(a, b)
        local at = left
        while at <= len do
            local t = at / len
            out[#out + 1] = { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t }
            at += SPACING
        end
        left = at - len
    end
    local last = path[#path]
    if gap(out[#out], last) > 1 then out[#out + 1] = { x = last.x, y = last.y } end
    return out
end

local function smooth(line)
    local out = table.create(#line)
    for i, p in ipairs(line) do
        local a, b = line[i - 1], line[i + 1]
        out[i] = a and b and { x = (a.x + 2 * p.x + b.x) / 4, y = (a.y + 2 * p.y + b.y) / 4 } or p
    end
    return out
end

local function sketch(way)
    local out = {}
    for n, leg in ipairs(way.legs) do
        if #leg.path > 1 then
            for _, p in ipairs(smooth(spread(leg.path))) do
                p.leg = n
                out[#out + 1] = p
            end
        end
    end
    return #out > 1 and out or nil
end

local function off(p, a, b)
    local dx, dy, dz = b.wx - a.wx, b.wy - a.wy, b.wz - a.wz
    local px, py, pz = p.wx - a.wx, p.wy - a.wy, p.wz - a.wz
    local len = dx * dx + dy * dy + dz * dz
    local t = len > 0 and math.clamp((px * dx + py * dy + pz * dz) / len, 0, 1) or 0
    return (px - dx * t) ^ 2 + (py - dy * t) ^ 2 + (pz - dz * t) ^ 2
end

local function straighten(points)
    local keep, stack, first = { [1] = true, [#points] = true }, {}, 1
    for i = 2, #points + 1 do
        if i > #points or points[i].leg ~= points[first].leg then
            keep[first], keep[i - 1] = true, true
            stack[#stack + 1] = { first, i - 1 }
            first = i
        end
    end
    while #stack > 0 do
        local s = table.remove(stack)
        local worst, at = FLAT * FLAT, nil
        for i = s[1] + 1, s[2] - 1 do
            local d = off(points[i], points[s[1]], points[s[2]])
            if d > worst then worst, at = d, i end
        end
        if at then
            keep[at] = true
            stack[#stack + 1] = { s[1], at }
            stack[#stack + 1] = { at, s[2] }
        end
    end
    local out = {}
    for i, p in ipairs(points) do
        if keep[i] then
            p.i = i
            out[#out + 1] = p
        end
    end
    return out
end

local function ground()
    for i = filled + 1, math.min(#draft, filled + BATCH) do
        local p = draft[i]
        local w = core.nav.grid_to_world(math.floor(p.x), math.floor(p.y))
        local before = draft[i - 1]
        p.wz = w and w.z or before and before.wz or 0
        p.wx, p.wy = (p.x + 0.5) * cell_size, (p.y + 0.5) * cell_size
        filled = i
    end
    if filled == #draft then
        Route.points, Route.line, Route.at, draft = draft, straighten(draft), 1, nil
        Route.lost = false
    end
end

local function search(aim, now)
    queued_at = now
    goal = { x = aim.x, y = aim.y }
    local cell = core.nav.find_walkable_cell(math.floor(aim.x), math.floor(aim.y), 25) or goal
    local why
    job, why = core.nav.find_way_job(Hunt.me, { x = cell.x, y = cell.y })
    if not job then wait = tostring(why):find("loading", 1, true) and RETRY_MS or LOST_MS end
end

local function nearest(from, to)
    local best, at = math.huge, math.max(1, from)
    for i = math.max(1, from), math.min(#Route.points, to) do
        local d = gap(Route.points[i], Hunt.me)
        if d < best then best, at = d, i end
    end
    return best, at
end

local function follow()
    local d, at = nearest(Route.at - BEHIND, Route.at + AHEAD)
    if d > STRAY then d, at = nearest(1, #Route.points) end
    Route.at = at
    return d
end

function Route.poll()
    if not job then return end
    local way, why = job:poll()
    if way then
        job, wait = nil, REFRESH_MS
        local line = way.legs and sketch(way)
        if line then draft, filled = line, 0 end
    elseif why ~= "pending" then
        job, wait = nil, why == "stale" and RETRY_MS or LOST_MS
        if why ~= "stale" then Route.points, Route.line, Route.lost = {}, {}, true end
    end
end

function Route.left()
    return math.max(0, #Route.points - Route.at) * SPACING
end

function Route.tick(now)
    local aim = Hunt.aim()
    if not aim then
        if Route.id then Route.reset() end
        return
    end
    if Route.id ~= aim.id then
        Route.reset()
        Route.id = aim.id
    end
    if not cell_size then
        local a, b = core.nav.grid_to_world(Hunt.me.x, Hunt.me.y), core.nav.grid_to_world(Hunt.me.x + 1, Hunt.me.y)
        if not a or not b then return end
        cell_size = b.x - a.x
    end
    local astray = #Route.points > 0 and follow() > STRAY
    if draft then ground() end
    Route.poll()
    if job or draft then return end
    local chase = goal and gap(goal, aim) > MOVED
    local pause = wait
    if wait == REFRESH_MS and (astray or chase) then pause = astray and RETRY_MS or CHASE_MS end
    if now - queued_at >= pause then search(aim, now) end
end

return Route
