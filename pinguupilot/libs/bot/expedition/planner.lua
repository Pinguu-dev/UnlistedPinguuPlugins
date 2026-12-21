local floor = math.floor
local sqrt = math.sqrt

local P = {}

P.DEFAULT_GRID_SIZE = 10
P.YIELD_EVERY = 2
P.MIN_SEPARATION = 20
P.REACH_GRID = 23
P.WELL_TYPE = "OilWell"
P.WELL_BLAST_RADIUS = 130
P.WELL_RANGE_BONUS = 8

local MIN_SEPARATION_SQ = P.MIN_SEPARATION * P.MIN_SEPARATION

local function to_float32(value)
    if value == 0 then return 0 end
    local mantissa, exponent = math.frexp(value)
    return math.ldexp(floor(mantissa * 16777216 + 0.5) / 16777216, exponent)
end

function P.effective_range(base, stat_pct, area_pct, wells)
    local area_factor = floor(sqrt(100 * math.max(0, 100 + (area_pct or 0))))
    local radius_mul = math.max(0, to_float32(to_float32(100 + (stat_pct or 0)) / 100))
    local radius = to_float32(to_float32(to_float32(area_factor * radius_mul) / 100) * (base + P.WELL_RANGE_BONUS * (wells or 0)))
    return math.min(255, floor(radius))
end

local function dist_sq(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return dx * dx + dy * dy
end
P.dist_sq = dist_sq

local function max_explosives(placed_count, left)
    return (placed_count or 0) + (left or 0)
end

local function target_value(t, placed, maxn)
    local v = t.value
    if type(v) == "function" then return v(placed, maxn) or 0 end
    return v or 0
end

local function maybe_yield(ctx)
    local c = ctx.yield_counter
    if not c then return end
    c.value += 1
    if c.value % P.YIELD_EVERY == 0 and coroutine.isyieldable() then coroutine.yield() end
end

local function heap_push(heap, cost, gx, gy)
    local n = #heap + 1
    heap[n] = { cost = cost, gx = gx, gy = gy }
    local i = n
    while i > 1 do
        local parent = floor(i / 2)
        if heap[parent].cost <= heap[i].cost then break end
        heap[parent], heap[i] = heap[i], heap[parent]
        i = parent
    end
end

local function heap_pop(heap)
    local n = #heap
    local top = heap[1]
    heap[1] = heap[n]
    heap[n] = nil
    n -= 1
    local i = 1
    while true do
        local l, r, s = i * 2, i * 2 + 1, i
        if l <= n and heap[l].cost < heap[s].cost then s = l end
        if r <= n and heap[r].cost < heap[s].cost then s = r end
        if s == i then break end
        heap[i], heap[s] = heap[s], heap[i]
        i = s
    end
    return top.cost, top.gx, top.gy
end

local function sample(is_walkable, gx, gy, g)
    return is_walkable((gx + 0.5) * g, (gy + 0.5) * g)
end

function P.reach_build(is_walkable, hx, hy, max_range, g)
    g = g or P.REACH_GRID
    local hgx, hgy = floor(hx / g), floor(hy / g)
    local reach = { [hgy] = { [hgx] = 0 } }
    local heap = {}
    heap_push(heap, 0, hgx, hgy)
    local diag = g * 1.41421
    while #heap > 0 do
        local cost, gx, gy = heap_pop(heap)
        local row = reach[gy]
        if not (row and row[gx] ~= cost) then
            for dy = -1, 1 do
                for dx = -1, 1 do
                    if dx == 0 and dy == 0 then continue end
                    local step
                    if dx == 0 or dy == 0 then
                        step = g
                    else
                        if not sample(is_walkable, gx + dx, gy, g) or not sample(is_walkable, gx, gy + dy, g) then continue end
                        step = diag
                    end
                    local nx, ny = gx + dx, gy + dy
                    if not sample(is_walkable, nx, ny, g) then continue end
                    local nc = cost + step
                    if nc > max_range then continue end
                    local nrow = reach[ny]
                    if nrow and nrow[nx] ~= nil and nc >= nrow[nx] then continue end
                    if not nrow then
                        nrow = {}
                        reach[ny] = nrow
                    end
                    nrow[nx] = nc
                    heap_push(heap, nc, nx, ny)
                end
            end
        end
    end
    return reach
end

function P.reach_get(cache, is_walkable, hx, hy, max_range, g)
    g = g or P.REACH_GRID
    local key = string.format("%d,%d", floor(hx / g), floor(hy / g))
    local set = cache[key]
    if not set then
        set = P.reach_build(is_walkable, hx, hy, max_range, g)
        cache[key] = set
    end
    return set
end

function P.reachable(set, x, y, g)
    g = g or P.REACH_GRID
    local row = set[floor(y / g)]
    return row ~= nil and row[floor(x / g)] ~= nil
end

function P.well_relay(targets)
    local wells = {}
    for i = 1, #targets do
        if targets[i].actorType == P.WELL_TYPE then wells[#wells + 1] = i end
    end
    if #wells == 0 then return { hasWells = false } end
    local parent = {}
    for _, w in ipairs(wells) do parent[w] = w end
    local function find(x)
        while parent[x] ~= x do
            parent[x] = parent[parent[x]]
            x = parent[x]
        end
        return x
    end
    local R = P.WELL_BLAST_RADIUS
    for i = 1, #wells do
        local a = wells[i]
        local ta = targets[a]
        for j = i + 1, #wells do
            local b = wells[j]
            local tb = targets[b]
            local link = R + (tb.size or 0)
            if dist_sq(ta.x, ta.y, tb.x, tb.y) <= link * link then parent[find(a)] = find(b) end
        end
    end
    local root_cid, comps, comp_of = {}, {}, {}
    for _, w in ipairs(wells) do
        local root = find(w)
        local cid = root_cid[root]
        if cid == nil then
            cid = #comps + 1
            root_cid[root] = cid
            comps[cid] = { wellCount = 0, wells = {}, closureTargets = {} }
        end
        local c = comps[cid]
        c.wells[#c.wells + 1] = w
        c.wellCount += 1
        comp_of[w] = cid
    end
    for cid = 1, #comps do
        local c = comps[cid]
        local seen = {}
        for _, w in ipairs(c.wells) do
            local tw = targets[w]
            for ti = 1, #targets do
                if not seen[ti] and targets[ti].actorType ~= P.WELL_TYPE then
                    local reach = R + (targets[ti].size or 0)
                    if dist_sq(tw.x, tw.y, targets[ti].x, targets[ti].y) <= reach * reach then
                        seen[ti] = true
                        c.closureTargets[#c.closureTargets + 1] = ti
                    end
                end
            end
        end
        table.sort(c.closureTargets)
    end
    return { hasWells = true, wellIndices = wells, componentOf = comp_of, components = comps }
end

function P.forbidden_model(targets, relay, base, stat_pct, area_pct, forbidden_idx)
    local total_wells = relay.hasWells and #relay.wellIndices or 0
    local eff_max = P.effective_range(base, stat_pct, area_pct, total_wells)
    local fset = {}
    for _, i in ipairs(forbidden_idx) do fset[i] = true end
    local ftargets = {}
    for _, i in ipairs(forbidden_idx) do
        local t = targets[i]
        ftargets[#ftargets + 1] = { x = t.x, y = t.y, size = t.size or 0 }
    end
    local fcomps = {}
    if relay.hasWells then
        for cid, c in ipairs(relay.components) do
            for _, ti in ipairs(c.closureTargets) do
                if fset[ti] then
                    fcomps[cid] = true
                    break
                end
            end
        end
    end
    local function reject(cx, cy, r, triggered)
        for _, f in ipairs(ftargets) do
            local range = eff_max + f.size
            if dist_sq(cx, cy, f.x, f.y) <= range * range then return true end
        end
        r = r or relay
        if r.hasWells then
            for _, w in ipairs(r.wellIndices) do
                local cid = r.componentOf[w]
                if fcomps[cid] and (not triggered or not triggered[cid]) then
                    local wt = targets[w]
                    local range = eff_max + (wt.size or 0)
                    if dist_sq(cx, cy, wt.x, wt.y) <= range * range then return true end
                end
            end
        end
        return false
    end
    return { active = #forbidden_idx > 0, reject = reject, effRangeMax = eff_max }
end

local function new_chain()
    return { wells = 0, covered = {}, comps = {} }
end

local function process(state, relay, targets, px, py, placed_n, base, stat_pct, area_pct, maxn)
    local covered = state.covered
    local eff = P.effective_range(base, stat_pct, area_pct, state.wells)
    local added = 0
    local new_comps
    for ti = 1, #targets do
        if not covered[ti] then
            local t = targets[ti]
            local r = eff + (t.size or 0)
            if dist_sq(px, py, t.x, t.y) <= r * r then
                covered[ti] = true
                added += target_value(t, placed_n, maxn)
                if relay.hasWells then
                    local cid = relay.componentOf[ti]
                    if cid ~= nil and not state.comps[cid] then
                        new_comps = new_comps or {}
                        new_comps[cid] = true
                    end
                end
            end
        end
    end
    if new_comps then
        local cids = {}
        for cid in pairs(new_comps) do cids[#cids + 1] = cid end
        table.sort(cids)
        for _, cid in ipairs(cids) do
            local c = relay.components[cid]
            state.comps[cid] = true
            state.wells += c.wellCount
            for _, wi in ipairs(c.wells) do covered[wi] = true end
            for _, ci in ipairs(c.closureTargets) do
                if not covered[ci] then
                    covered[ci] = true
                    added += target_value(targets[ci], placed_n, maxn)
                end
            end
        end
    end
    return added
end

local function prefix_state(relay, targets, placed, base, stat_pct, area_pct, maxn)
    local state = new_chain()
    for i = 1, #placed do
        process(state, relay, targets, placed[i].x, placed[i].y, i - 1, base, stat_pct, area_pct, maxn)
    end
    return state
end

local function chain_value(targets, placed, news, base, stat_pct, area_pct, maxn, relay)
    local state = new_chain()
    local total = 0
    for i = 1, #placed do
        total += process(state, relay, targets, placed[i].x, placed[i].y, i - 1, base, stat_pct, area_pct, maxn)
    end
    for i = 1, #news do
        total += process(state, relay, targets, news[i].x, news[i].y, #placed + i - 1, base, stat_pct, area_pct, maxn)
    end
    return total
end

local function rescore(targets, placed, placements, base, stat_pct, area_pct, maxn, relay)
    local with = chain_value(targets, placed, placements, base, stat_pct, area_pct, maxn, relay)
    local without = chain_value(targets, placed, {}, base, stat_pct, area_pct, maxn, relay)
    local state = prefix_state(relay, targets, placed, base, stat_pct, area_pct, maxn)
    for i = 1, #placements do
        placements[i].value = process(state, relay, targets, placements[i].x, placements[i].y, #placed + i - 1, base, stat_pct, area_pct, maxn)
    end
    return with - without
end

local function placeable(ctx, x, y)
    local cache = ctx.place_cache
    if cache[y] and cache[y][x] ~= nil then return cache[y][x] end
    for ny = y - 2, y + 2 do
        for nx = x - 2, x + 2 do
            if not ctx.is_walkable(nx, ny) then
                for py = ny - 2, ny + 2 do
                    cache[py] = cache[py] or {}
                    for px = nx - 2, nx + 2 do cache[py][px] = false end
                end
                return false
            end
        end
    end
    cache[y] = cache[y] or {}
    cache[y][x] = true
    return true
end

local function spaced(ctx, cx, cy)
    for _, e in ipairs(ctx.placed) do
        if dist_sq(cx, cy, e.x, e.y) <= MIN_SEPARATION_SQ then return false end
    end
    local fm = ctx.forbidden
    if fm and fm.active and fm.reject(cx, cy, ctx.relay, ctx.prefix.comps) then return false end
    return true
end

local function score(ctx, cx, cy)
    local value, ids, local_cov = 0, {}, {}
    local eff = ctx.prefix_range
    local targets = ctx.targets
    for ti = 1, #targets do
        local t = targets[ti]
        local tr = eff + (t.size or 0)
        if tr * tr >= dist_sq(cx, cy, t.x, t.y) and not ctx.prefix.covered[ti] then
            local_cov[ti] = true
            value += target_value(t, #ctx.placed, ctx.maxn)
            if t.id ~= nil then ids[#ids + 1] = t.id end
        end
    end
    local relay = ctx.relay
    if relay and relay.hasWells then
        local new_comps
        for _, w in ipairs(relay.wellIndices) do
            local tw = targets[w]
            local r = eff + (tw.size or 0)
            local cid = relay.componentOf[w]
            if not ctx.prefix.comps[cid] and dist_sq(cx, cy, tw.x, tw.y) <= r * r then
                new_comps = new_comps or {}
                new_comps[cid] = true
            end
        end
        if new_comps then
            local cids = {}
            for cid in pairs(new_comps) do cids[#cids + 1] = cid end
            table.sort(cids)
            for _, cid in ipairs(cids) do
                for _, ci in ipairs(relay.components[cid].closureTargets) do
                    if not ctx.prefix.covered[ci] and not local_cov[ci] then
                        local_cov[ci] = true
                        local t = targets[ci]
                        value += target_value(t, #ctx.placed, ctx.maxn)
                        if t.id ~= nil then ids[#ids + 1] = t.id end
                    end
                end
            end
        end
    end
    return value, ids
end

local function evaluate(ctx, x, y)
    local cx, cy = x + ctx.half, y + ctx.half
    if not P.reachable(ctx.reach_set, cx, cy) then return nil end
    if not placeable(ctx, cx, cy) then return nil end
    if not spaced(ctx, cx, cy) then return nil end
    local value, ids = score(ctx, cx, cy)
    return cx, cy, value, ids
end

local function greedy_checked(ctx, min_x, max_x, min_y, max_y)
    local cells = {}
    local ox, oy = ctx.origin.x, ctx.origin.y
    for x = min_x, max_x, ctx.grid do
        for y = min_y, max_y, ctx.grid do
            local cx, cy = floor(x + ctx.half), floor(y + ctx.half)
            if dist_sq(cx, cy, ox, oy) <= ctx.range_sq and spaced(ctx, cx, cy) then cells[#cells + 1] = { x = cx, y = cy } end
        end
    end
    if #cells == 0 then return { value = 0 } end
    local verdicts = ctx.check(cells, { x = floor(ox + 0.5), y = floor(oy + 0.5) }, ctx.placed)
    if type(verdicts) ~= "table" then return nil end
    local best, seen = { value = 0 }, {}
    for i, v in ipairs(verdicts) do
        if type(v) == "table" and v.ok == true then
            local l = type(v.landing) == "table" and v.landing or cells[i]
            local lx, ly = floor(l.x), floor(l.y)
            local key = lx * 100000 + ly
            if not seen[key] and (v.lands ~= false or spaced(ctx, lx, ly)) then
                seen[key] = true
                local value, ids = score(ctx, lx, ly)
                if value > best.value then best = { value = value, x = lx, y = ly, ids = ids } end
            end
        end
        if i % 64 == 0 then maybe_yield(ctx) end
    end
    return best
end

local function greedy(ctx)
    local range = math.sqrt(ctx.range_sq)
    local step, half = ctx.grid, ctx.half
    local min_x = floor((ctx.origin.x - range - half) / step) * step
    local max_x = floor((ctx.origin.x + range - half) / step) * step
    local min_y = floor((ctx.origin.y - range - half) / step) * step
    local max_y = floor((ctx.origin.y + range - half) / step) * step
    if ctx.check then
        local checked = greedy_checked(ctx, min_x, max_x, min_y, max_y)
        if checked then return checked end
    end
    local best = { value = 0 }
    for x = min_x, max_x, step do
        for y = min_y, max_y, step do
            local cx, cy, value, ids = evaluate(ctx, x, y)
            if cx and value > best.value then
                best = { value = value, x = cx, y = cy, ids = ids }
            end
        end
        maybe_yield(ctx)
    end
    return best
end

local function build_ctx(params)
    local origin = params.origin
    if origin == nil or params.placementRange == nil or params.explosionBaseRange == nil then return nil end
    if params.explosivesLeft ~= nil and params.explosivesLeft <= 0 then return nil end
    local placed = params.placed or {}
    local maxn = max_explosives(#placed, params.explosivesLeft)
    local relay = params.wellRelay or P.well_relay(params.targets or {})
    local prefix = prefix_state(relay, params.targets or {}, placed, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, maxn)
    local reach_cache = params.reachCache or {}
    return {
        origin = origin, targets = params.targets or {}, placed = placed,
        grid = params.gridSize or P.DEFAULT_GRID_SIZE, half = (params.gridSize or P.DEFAULT_GRID_SIZE) / 2,
        range_sq = params.placementRange * params.placementRange,
        reach_set = params.reachSet or P.reach_get(reach_cache, params.isWalkable, origin.x, origin.y, params.placementRange, P.REACH_GRID),
        is_walkable = params.isWalkable, place_cache = params.placeCache or {}, yield_counter = params.yieldCounter,
        maxn = maxn, relay = relay, forbidden = params.forbiddenModel, prefix = prefix, check = params.checkCells,
        prefix_range = P.effective_range(params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, prefix.wells),
    }
end

function P.solve_next(params)
    local ctx = build_ctx(params)
    if not ctx then return nil end
    local best = greedy(ctx)
    if best.x == nil then return nil end
    return { x = best.x, y = best.y, value = best.value, coveredTargetIds = best.ids or {} }
end

function P.solve_all(params)
    params.placeCache = params.placeCache or {}
    params.reachCache = params.reachCache or {}
    params.yieldCounter = params.yieldCounter or { value = 0 }
    params.wellRelay = params.wellRelay or P.well_relay(params.targets or {})
    if params.forbiddenModel == nil and params.forbiddenTargetIndices ~= nil then
        params.forbiddenModel = P.forbidden_model(params.targets or {}, params.wellRelay, params.explosionBaseRange,
            params.explosionStatPercent, params.explosionAreaStatPercent, params.forbiddenTargetIndices)
    end
    local placed = {}
    for i, p in ipairs(params.placed or {}) do placed[i] = p end
    local placements = {}
    for _ = 1, params.explosivesLeft or 1 do
        local origin = placed[#placed] or params.origin
        local step = {}
        for k, v in pairs(params) do step[k] = v end
        step.origin = origin
        step.placed = placed
        step.reachSet = P.reach_get(params.reachCache, params.isWalkable, origin.x, origin.y, params.placementRange, P.REACH_GRID)
        local best = P.solve_next(step)
        if not best then break end
        placements[#placements + 1] = best
        placed[#placed + 1] = { x = best.x, y = best.y }
    end
    local maxn = max_explosives(#(params.placed or {}), params.explosivesLeft)
    local total = rescore(params.targets or {}, params.placed or {}, placements, params.explosionBaseRange,
        params.explosionStatPercent, params.explosionAreaStatPercent, maxn, params.wellRelay)
    local fm = params.forbiddenModel
    return {
        placements = placements, totalValue = total, targets = params.targets or {}, forbiddenModel = fm,
        blockedByRelicBlacklist = fm ~= nil and fm.active and #placements == 0 and #(params.placed or {}) == 0,
    }
end

return P
