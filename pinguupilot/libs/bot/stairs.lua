local Stairs = {}

local SAME_PAD = 12
local CROSS_COST = 5
local GUESS_COST = 200
local GOAL_RADIUS = 3

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function pad_at(pads, cell)
    local best, bd = nil, SAME_PAD
    for i, p in ipairs(pads) do
        local d = dist(p, cell)
        if d <= bd then best, bd = i, d end
    end
    return best
end

local function learned(pads)
    local pairs_of = {}
    for _, l in ipairs(core.nav.get_links() or {}) do
        if l.source == "crossing" then
            local a, b = pad_at(pads, l.from), pad_at(pads, l.to)
            if a and b and a ~= b then pairs_of[a], pairs_of[b] = b, a end
        end
    end
    return pairs_of
end

local function on_foot(from, to, radius)
    return core.nav.is_reachable({ x = to.x, y = to.y }, radius, { from = { x = from.x, y = from.y } }) == true
end

local function given_up(pad, dead)
    for _, d in ipairs(dead or {}) do
        if dist(pad, d) <= d.radius then return true end
    end
    return false
end

function Stairs.next(from, dest, dead)
    local area = core.object_manager.get_current_area()
    local pads = area and area:get_telepads()
    if type(pads) ~= "table" or #pads < 3 then return nil end
    local known = learned(pads)
    if next(known) == nil or on_foot(from, dest, 0) then return nil end
    local cost, first, open = {}, {}, {}
    for i, p in ipairs(pads) do
        if on_foot(from, p, GOAL_RADIUS) then
            cost[i], open[i] = dist(from, p), true
        end
    end
    local best, best_cost = nil, math.huge
    while next(open) ~= nil do
        local i = nil
        for k in pairs(open) do
            if not i or cost[k] < cost[i] then i = k end
        end
        open[i] = nil
        local p = pads[i]
        if first[i] and cost[i] + dist(p, dest) < best_cost and on_foot(p, dest, GOAL_RADIUS) then
            best, best_cost = first[i], cost[i] + dist(p, dest)
        end
        for j, q in ipairs(pads) do
            if j ~= i then
                local step, crossing = nil, false
                if known[i] == j then
                    step, crossing = CROSS_COST, true
                elseif q.region == p.region then
                    step = dist(p, q)
                elseif not known[i] and not known[j] then
                    step, crossing = GUESS_COST, true
                end
                if crossing and not first[i] and given_up(p, dead) then step = nil end
                if step and (not cost[j] or cost[i] + step < cost[j]) then
                    cost[j], open[j] = cost[i] + step, true
                    first[j] = first[i] or crossing and { x = p.x, y = p.y, lands = { x = q.x, y = q.y } } or nil
                end
            end
        end
    end
    return best
end

return Stairs
