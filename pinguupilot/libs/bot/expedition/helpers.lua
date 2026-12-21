local floor = math.floor
local sqrt = math.sqrt
local band = bit32.band
local bnot = bit32.bnot
local rshift = bit32.rshift

local H = {}

H.MIN_SEPARATION = 20
H.REACH_GRID = 23
H.WELL_TYPE = "OilWell"
H.WELL_BLAST_RADIUS = 130
H.WELL_RANGE_BONUS = 8
H.SLICE_S = 0.002
H.CHECK_BATCH = 256

local function to_float32(value)
    if value == 0 then return 0 end
    local mantissa, exponent = math.frexp(value)
    return math.ldexp(floor(mantissa * 16777216 + 0.5) / 16777216, exponent)
end

function H.effective_range(base, stat_pct, area_pct, wells)
    local area_factor = floor(sqrt(100 * math.max(0, 100 + (area_pct or 0))))
    local radius_mul = math.max(0, to_float32(to_float32(100 + (stat_pct or 0)) / 100))
    local radius = to_float32(to_float32(to_float32(area_factor * radius_mul) / 100) * (base + H.WELL_RANGE_BONUS * (wells or 0)))
    return math.min(255, floor(radius))
end

local function dist_sq(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return dx * dx + dy * dy
end
H.dist_sq = dist_sq

function H.max_explosives(placed_count, left)
    return (placed_count or 0) + (left or 0)
end

function H.has_dynamic(t)
    return type(t.value) == "function"
end

function H.any_dynamic(targets)
    for i = 1, #targets do
        if H.has_dynamic(targets[i]) then return true end
    end
    return false
end

function H.target_value(t, placed, maxn)
    local v = t.value
    if type(v) == "function" then return v(placed, maxn) or 0 end
    return v or 0
end

function H.reference_value(t, maxn)
    return H.target_value(t, 0, maxn)
end

function H.maybe_yield(p, progress)
    local c = p.yieldCounter
    if not c then return end
    if progress ~= nil then c.progress = progress end
    c.value = (c.value or 0) + 1
    local t = os.clock()
    if t - (c.slice or 0) < H.SLICE_S or not coroutine.isyieldable() then return end
    coroutine.yield()
    local now = os.clock()
    c.idle = (c.idle or 0) + (now - t)
    c.slice = now
end

function H.busy_clock(p)
    local c = p.yieldCounter
    return os.clock() - (c and c.idle or 0)
end

function H.sort(list, less, p)
    local n = #list
    if n < 2 then return list end
    if n <= 256 or not p or not p.yieldCounter then
        table.sort(list, less)
        return list
    end
    local src, dst = list, {}
    local width = 1
    local ops = 0
    while width < n do
        local i = 1
        while i <= n do
            local mid = math.min(i + width, n + 1)
            local hi = math.min(i + 2 * width, n + 1)
            local a, b, k = i, mid, i
            while a < mid and b < hi do
                if less(src[b], src[a]) then
                    dst[k] = src[b]
                    b += 1
                else
                    dst[k] = src[a]
                    a += 1
                end
                k += 1
            end
            while a < mid do
                dst[k] = src[a]
                a += 1
                k += 1
            end
            while b < hi do
                dst[k] = src[b]
                b += 1
                k += 1
            end
            ops += hi - i
            if ops >= 2048 then
                ops = 0
                H.maybe_yield(p)
            end
            i = hi
        end
        src, dst = dst, src
        width *= 2
    end
    if src ~= list then
        for i = 1, n do list[i] = src[i] end
    end
    return list
end

function H.with_band(params, base, span)
    local copy = {}
    for k, v in pairs(params) do copy[k] = v end
    copy.progressBase = base
    copy.progressSpan = span
    return copy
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

function H.reach_build(is_walkable, hx, hy, max_range, g)
    g = g or H.REACH_GRID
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
                    if not (dx == 0 and dy == 0) then
                        local step
                        if dx == 0 or dy == 0 then
                            step = g
                        elseif sample(is_walkable, gx + dx, gy, g) and sample(is_walkable, gx, gy + dy, g) then
                            step = diag
                        end
                        local nx, ny = gx + dx, gy + dy
                        if step and sample(is_walkable, nx, ny, g) then
                            local nc = cost + step
                            if nc <= max_range then
                                local nrow = reach[ny]
                                if not (nrow and nrow[nx] ~= nil and nc >= nrow[nx]) then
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
                end
            end
        end
    end
    return reach
end

function H.reach_get(cache, is_walkable, hx, hy, max_range, g)
    g = g or H.REACH_GRID
    local key = string.format("%d,%d", floor(hx / g), floor(hy / g))
    local set = cache[key]
    if not set then
        set = H.reach_build(is_walkable, hx, hy, max_range, g)
        cache[key] = set
    end
    return set
end

function H.reachable(set, x, y, g)
    g = g or H.REACH_GRID
    local row = set[floor(y / g)]
    return row ~= nil and row[floor(x / g)] ~= nil
end

function H.reach_of(params, hx, hy)
    params.reachCache = params.reachCache or {}
    return H.reach_get(params.reachCache, params.isWalkable, hx, hy, params.placementRange, H.REACH_GRID)
end

function H.check_placeable(ctx, x, y)
    local cache = ctx.placeCache
    if cache[y] and cache[y][x] ~= nil then return cache[y][x] end
    for ny = y - 2, y + 2 do
        for nx = x - 2, x + 2 do
            if not ctx.isWalkable(nx, ny) then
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

function H.place_ctx(params)
    params.placeCache = params.placeCache or {}
    return { placeCache = params.placeCache, isWalkable = params.isWalkable }
end

function H.well_relay(targets)
    local wells = {}
    for i = 1, #targets do
        if targets[i].actorType == H.WELL_TYPE then wells[#wells + 1] = i end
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
    local R = H.WELL_BLAST_RADIUS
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
                if not seen[ti] and targets[ti].actorType ~= H.WELL_TYPE then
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

function H.collect_cell_closure(relay, cx, cy, tx, ty, trsq, out)
    for _, w in ipairs(relay.wellIndices) do
        local dx, dy = cx - tx[w], cy - ty[w]
        if dx * dx + dy * dy <= trsq[w] then
            for _, ti in ipairs(relay.components[relay.componentOf[w]].closureTargets) do out[ti] = true end
        end
    end
end

function H.forbidden_model(targets, relay, base, stat_pct, area_pct, forbidden_idx)
    local total_wells = relay.hasWells and #relay.wellIndices or 0
    local eff_max = H.effective_range(base, stat_pct, area_pct, total_wells)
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
    return { active = #forbidden_idx > 0, reject = reject, effRangeMax = eff_max, forbiddenTargets = ftargets, forbiddenComponents = fcomps }
end

function H.new_chain()
    return { wells = 0, covered = {}, comps = {} }
end

function H.process(state, relay, targets, px, py, placed_n, base, stat_pct, area_pct, maxn, ids)
    local covered = state.covered
    local eff = H.effective_range(base, stat_pct, area_pct, state.wells)
    local added = 0
    local new_comps
    for ti = 1, #targets do
        if not covered[ti] then
            local t = targets[ti]
            local r = eff + (t.size or 0)
            if dist_sq(px, py, t.x, t.y) <= r * r then
                covered[ti] = true
                added += H.target_value(t, placed_n, maxn)
                if ids and t.id ~= nil then ids[#ids + 1] = t.id end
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
                    added += H.target_value(targets[ci], placed_n, maxn)
                    if ids and targets[ci].id ~= nil then ids[#ids + 1] = targets[ci].id end
                end
            end
        end
    end
    return added
end

function H.chain_value(targets, placed, news, base, stat_pct, area_pct, maxn, relay)
    relay = relay or H.well_relay(targets)
    placed = placed or {}
    news = news or {}
    local state = H.new_chain()
    local total = 0
    for i = 1, #placed do
        total += H.process(state, relay, targets, placed[i].x, placed[i].y, i - 1, base, stat_pct, area_pct, maxn)
    end
    for i = 1, #news do
        total += H.process(state, relay, targets, news[i].x, news[i].y, #placed + i - 1, base, stat_pct, area_pct, maxn)
    end
    return total
end

function H.prefix_state(relay, targets, placed, base, stat_pct, area_pct, maxn)
    relay = relay or H.well_relay(targets)
    placed = placed or {}
    local state = H.new_chain()
    for i = 1, #placed do
        H.process(state, relay, targets, placed[i].x, placed[i].y, i - 1, base, stat_pct, area_pct, maxn)
    end
    return state
end

function H.rescore(targets, placed, placements, base, stat_pct, area_pct, maxn, relay)
    relay = relay or H.well_relay(targets)
    placed = placed or {}
    local with = H.chain_value(targets, placed, placements, base, stat_pct, area_pct, maxn, relay)
    local without = H.chain_value(targets, placed, {}, base, stat_pct, area_pct, maxn, relay)
    local state = H.prefix_state(relay, targets, placed, base, stat_pct, area_pct, maxn)
    for i = 1, #placements do
        placements[i].value = H.process(state, relay, targets, placements[i].x, placements[i].y, #placed + i - 1, base, stat_pct, area_pct, maxn)
    end
    return with - without
end

function H.annotate(targets, placed, placements, base, stat_pct, area_pct, maxn, relay)
    relay = relay or H.well_relay(targets)
    placed = placed or {}
    local state = H.prefix_state(relay, targets, placed, base, stat_pct, area_pct, maxn)
    for i = 1, #placements do
        local ids = {}
        placements[i].value = H.process(state, relay, targets, placements[i].x, placements[i].y, #placed + i - 1, base, stat_pct, area_pct, maxn, ids)
        placements[i].coveredTargetIds = ids
    end
end

function H.marginal_from_words(targets, cell_words, covered_words, placed_n, maxn, word_count)
    local m = 0
    for w = 1, word_count do
        local diff = band(cell_words[w], bnot(covered_words[w]))
        local base = (w - 1) * 32
        local p = 0
        while diff ~= 0 do
            if band(diff, 1) ~= 0 then
                local t = targets[base + p + 1]
                if t ~= nil then m += H.target_value(t, placed_n, maxn) end
            end
            diff = rshift(diff, 1)
            p += 1
        end
    end
    return m
end

function H.empty_plan()
    return { totalValue = 0, placements = {} }
end

return H
