local H = require("bot.expedition.helpers")

local floor = math.floor
local ceil = math.ceil
local min = math.min
local max = math.max
local huge = math.huge

local N = {}

local function ceil_step(v, step)
    return ceil(v / step) * step
end

local function nearest(step, index, ring_limit, x, y)
    local rx = floor(x / step + 0.5) * step
    local ry = floor(y / step + 0.5) * step
    local col = index[rx]
    if col ~= nil and col[ry] ~= nil then return col[ry] end
    for radius = 1, ring_limit do
        local lo, hi = -radius, radius
        for dx = lo, hi do
            local ncol = index[rx + dx * step]
            if ncol ~= nil then
                if dx == lo or dx == hi then
                    for dy = lo, hi do
                        local id = ncol[ry + dy * step]
                        if id ~= nil then return id end
                    end
                else
                    local id_lo = ncol[ry + lo * step]
                    if id_lo ~= nil then return id_lo end
                    local id_hi = ncol[ry + hi * step]
                    if id_hi ~= nil then return id_hi end
                end
            end
        end
    end
    return nil
end

function N.node_at(graph, x, y)
    return nearest(graph.navStep, graph.nodeIndex, graph.ringLimit, x, y)
end

function N.hops(graph, src, x, y)
    local node = nearest(graph.navStep, graph.nodeIndex, graph.ringLimit, x, y)
    if node == nil then return huge end
    local hops = graph.hopsFrom[src]
    if hops == nil then return huge end
    local h = hops[node]
    if h == nil then return huge end
    return h
end

function N.path_from(graph, src, x, y)
    local node = nearest(graph.navStep, graph.nodeIndex, graph.ringLimit, x, y)
    local parent = graph.parentFrom[src]
    if node == nil or parent == nil or parent[node] == nil then return {} end
    local rev = {}
    local cur = node
    while cur ~= nil and cur ~= 0 do
        rev[#rev + 1] = cur
        cur = parent[cur]
    end
    local path = {}
    for i = #rev, 1, -1 do
        local id = rev[i]
        path[#path + 1] = { x = graph.nodeX[id], y = graph.nodeY[id] }
    end
    return path
end

function N.bfs(graph, sources, params)
    local adj = graph.adj
    local dist = {}
    for i = 1, graph.nodeCount do dist[i] = huge end
    local queue = {}
    local tail = 0
    for i = 1, #sources do
        local s = sources[i]
        if s ~= nil and dist[s] == huge then
            dist[s] = 0
            tail += 1
            queue[tail] = s
        end
    end
    local head = 1
    while head <= tail do
        local u = queue[head]
        head += 1
        local du = dist[u]
        local nb = adj[u]
        for k = 1, #nb do
            local v = nb[k]
            if dist[v] == huge then
                dist[v] = du + 1
                tail += 1
                queue[tail] = v
            end
        end
        if params and head % 256 == 0 then H.maybe_yield(params) end
    end
    return dist
end

function N.build(params, sources)
    local origin = params.origin
    local targets = params.targets or {}
    local range = params.placementRange
    local step = params.navStep or 20
    local pctx = H.place_ctx(params)
    local range_sq = range * range
    local sep_sq = H.MIN_SEPARATION * H.MIN_SEPARATION
    local base = params.progressBase or 0
    local span = params.progressSpan or 1
    local lo_x, hi_x, lo_y, hi_y = origin.x, origin.x, origin.y, origin.y
    for i = 1, #targets do
        local t = targets[i]
        lo_x = min(lo_x, t.x)
        hi_x = max(hi_x, t.x)
        lo_y = min(lo_y, t.y)
        hi_y = max(hi_y, t.y)
    end
    local min_x = floor((lo_x - range) / step) * step
    local max_x = ceil_step(hi_x + range, step)
    local min_y = floor((lo_y - range) / step) * step
    local max_y = ceil_step(hi_y + range, step)
    local nx, ny, index = {}, {}, {}
    local count = 0
    for x = min_x, max_x, step do
        local col
        for y = min_y, max_y, step do
            if H.check_placeable(pctx, x, y) then
                count += 1
                nx[count] = x
                ny[count] = y
                if col == nil then
                    col = {}
                    index[x] = col
                end
                col[y] = count
            end
        end
        H.maybe_yield(params)
    end
    local ring_limit = max((max_x - min_x) / step, (max_y - min_y) / step) + 1
    local reach = ceil_step(range, step)
    local adj = {}
    for n = 1, count do
        local x, y = nx[n], ny[n]
        local list = {}
        local cnt = 0
        for ox = -reach, reach, step do
            local ncol = index[x + ox]
            if ncol ~= nil then
                for oy = -reach, reach, step do
                    local m = ncol[y + oy]
                    if m ~= nil and m ~= n then
                        local d = ox * ox + oy * oy
                        if sep_sq < d and d <= range_sq then
                            cnt += 1
                            list[cnt] = m
                        end
                    end
                end
            end
        end
        adj[n] = list
        H.maybe_yield(params, base + span * 0.7 * ((n - 1) / count))
    end
    local hops_from, parent_from = {}, {}
    local src_count = #sources
    for s = 1, src_count do
        local src = sources[s]
        local start = nearest(step, index, ring_limit, src.x, src.y)
        local hops, parent = {}, {}
        if start ~= nil then
            hops[start] = 0
            parent[start] = 0
            local queue = { start }
            local head, tail = 1, 1
            while head <= tail do
                local u = queue[head]
                head += 1
                local du = hops[u]
                local nb = adj[u]
                for k = 1, #nb do
                    local v = nb[k]
                    if hops[v] == nil then
                        hops[v] = du + 1
                        parent[v] = u
                        tail += 1
                        queue[tail] = v
                    end
                end
                if head % 256 == 0 then H.maybe_yield(params) end
            end
        end
        hops_from[s] = hops
        parent_from[s] = parent
        H.maybe_yield(params, base + span * (0.7 + 0.3 * ((s - 1) / src_count)))
    end
    return {
        navStep = step, nodeCount = count, nodeX = nx, nodeY = ny, adj = adj, hopsFrom = hops_from,
        parentFrom = parent_from, nodeIndex = index, ringLimit = ring_limit,
    }
end

return N
