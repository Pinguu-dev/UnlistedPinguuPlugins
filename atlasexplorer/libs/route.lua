local World = require("world")

local Route = { tried_cost = 2 }

local heap, size = {}, 0

local function push(i, d)
    size += 1
    local at = size
    while at > 1 do
        local up = at // 2
        if heap[up].d <= d then break end
        heap[at] = heap[up]
        at = up
    end
    heap[at] = { i = i, d = d }
end

local function pop()
    local top, last = heap[1], heap[size]
    heap[size] = nil
    size -= 1
    if size > 0 then
        local at = 1
        while true do
            local kid = at * 2
            if kid > size then break end
            if kid < size and heap[kid + 1].d < heap[kid].d then kid += 1 end
            if heap[kid].d >= last.d then break end
            heap[at] = heap[kid]
            at = kid
        end
        heap[at] = last
    end
    return top.i, top.d
end

function Route.cost(i)
    return World.tried[i] and Route.tried_cost or 1
end

function Route.spread(free)
    local dist, prev, done = {}, {}, {}
    heap, size = {}, 0
    for i in pairs(free or {}) do
        dist[i] = 0
        push(i, 0)
    end
    for i = 1, World.n do
        if World.status[i] <= World.OPEN and not dist[i] then
            dist[i] = Route.cost(i)
            push(i, dist[i])
        end
    end
    while size > 0 do
        local i, d = pop()
        if not done[i] then
            done[i] = true
            if World.status[i] < World.LOCKED then
                for _, j in ipairs(World.links[i]) do
                    if not done[j] and World.status[j] ~= World.DONE then
                        local nd = d + Route.cost(j)
                        if nd < (dist[j] or math.huge) then
                            dist[j], prev[j] = nd, i
                            push(j, nd)
                        end
                    end
                end
            end
        end
    end
    return dist, prev
end

local function walk(i, prev)
    local out = {}
    while i do
        table.insert(out, 1, i)
        i = prev[i]
    end
    return out
end

function Route.plan(targets, most, dist, prev)
    local plan = { legs = {}, maps = 0, stop = {}, on = {} }
    local left, free = table.clone(targets), {}
    for step = 1, math.min(most or #targets, #targets) do
        if step > 1 or not dist then dist, prev = Route.spread(free) end
        local best, at = nil, nil
        for k, i in ipairs(left) do
            if dist[i] and World.status[i] ~= World.DONE and (not best or dist[i] < dist[best]) then best, at = i, k end
        end
        if not best then break end
        table.remove(left, at)
        local path = walk(best, prev)
        plan.maps += dist[best]
        plan.legs[#plan.legs + 1] = { target = best, path = path, maps = dist[best] }
        plan.stop[best] = #plan.legs
        for _, i in ipairs(path) do
            free[i], plan.on[i] = true, true
        end
    end
    return plan.legs[1] and plan or nil
end

return Route
