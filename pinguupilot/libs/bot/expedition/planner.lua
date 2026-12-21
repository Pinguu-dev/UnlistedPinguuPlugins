local H = require("bot.expedition.helpers")
local K = require("bot.expedition.algorithms.catalog")

local floor = math.floor

local P = {}

P.DEFAULT_GRID_SIZE = 10
P.DEFAULT_ALGORITHM = K.DEFAULT
P.MIN_SEPARATION = H.MIN_SEPARATION
P.REACH_GRID = H.REACH_GRID
P.WELL_TYPE = H.WELL_TYPE
P.WELL_BLAST_RADIUS = H.WELL_BLAST_RADIUS
P.WELL_RANGE_BONUS = H.WELL_RANGE_BONUS

P.effective_range = H.effective_range
P.dist_sq = H.dist_sq
P.reach_build = H.reach_build
P.reach_get = H.reach_get
P.reachable = H.reachable
P.well_relay = H.well_relay
P.forbidden_model = H.forbidden_model

P.algorithms = K.ids
P.algorithm_names = K.names
P.algorithm_name = K.name
P.algorithm_info = K.info
P.resolve_algorithm = K.resolve

local MIN_SEPARATION_SQ = H.MIN_SEPARATION * H.MIN_SEPARATION
local dist_sq = H.dist_sq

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
            value += H.target_value(t, #ctx.placed, ctx.maxn)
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
                        value += H.target_value(t, #ctx.placed, ctx.maxn)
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
    if not H.reachable(ctx.reach_set, cx, cy) then return nil end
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
        if i % 64 == 0 then H.maybe_yield(ctx) end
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
        H.maybe_yield(ctx)
    end
    return best
end

local function build_ctx(params)
    local origin = params.origin
    if origin == nil or params.placementRange == nil or params.explosionBaseRange == nil then return nil end
    if params.explosivesLeft ~= nil and params.explosivesLeft <= 0 then return nil end
    local placed = params.placed or {}
    local maxn = H.max_explosives(#placed, params.explosivesLeft)
    local relay = params.wellRelay or H.well_relay(params.targets or {})
    local prefix = H.prefix_state(relay, params.targets or {}, placed, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, maxn)
    local reach_cache = params.reachCache or {}
    return {
        origin = origin, targets = params.targets or {}, placed = placed,
        grid = params.gridSize or P.DEFAULT_GRID_SIZE, half = (params.gridSize or P.DEFAULT_GRID_SIZE) / 2,
        range_sq = params.placementRange * params.placementRange,
        reach_set = params.reachSet or H.reach_get(reach_cache, params.isWalkable, origin.x, origin.y, params.placementRange, H.REACH_GRID),
        is_walkable = params.isWalkable, place_cache = params.placeCache or {}, yieldCounter = params.yieldCounter,
        maxn = maxn, relay = relay, forbidden = params.forbiddenModel, prefix = prefix, check = params.checkCells,
        prefix_range = H.effective_range(params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, prefix.wells),
    }
end

function P.solve_next(params)
    local ctx = build_ctx(params)
    if not ctx then return nil end
    local best = greedy(ctx)
    if best.x == nil then return nil end
    return { x = best.x, y = best.y, value = best.value, coveredTargetIds = best.ids or {} }
end

local function copy_list(src)
    local out = {}
    for i, v in ipairs(src or {}) do out[i] = v end
    return out
end

local function prepare(params)
    params.placeCache = params.placeCache or {}
    params.reachCache = params.reachCache or {}
    params.clientCache = params.clientCache or {}
    params.yieldCounter = params.yieldCounter or { value = 0 }
    params.yieldCounter.slice = params.yieldCounter.slice or os.clock()
    params.wellRelay = params.wellRelay or H.well_relay(params.targets or {})
    if params.forbiddenModel == nil and params.forbiddenTargetIndices ~= nil then
        params.forbiddenModel = H.forbidden_model(params.targets or {}, params.wellRelay, params.explosionBaseRange,
            params.explosionStatPercent, params.explosionAreaStatPercent, params.forbiddenTargetIndices)
    end
    if params.explosionRange == nil and params.explosionBaseRange ~= nil then
        params.explosionRange = H.effective_range(params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, 0)
    end
    if params.explosionStatPercent == nil then params.explosionStatPercent = 0 end
    if params.explosionAreaStatPercent == nil then params.explosionAreaStatPercent = 0 end
end

local function solve_chain(params)
    local placed = copy_list(params.placed)
    local placements = {}
    for _ = 1, params.explosivesLeft or 1 do
        local origin = placed[#placed] or params.origin
        local step = {}
        for k, v in pairs(params) do step[k] = v end
        step.origin = origin
        step.placed = placed
        step.reachSet = H.reach_get(params.reachCache, params.isWalkable, origin.x, origin.y, params.placementRange, H.REACH_GRID)
        local best = P.solve_next(step)
        if not best then break end
        placements[#placements + 1] = best
        placed[#placed + 1] = { x = best.x, y = best.y }
    end
    local maxn = H.max_explosives(#(params.placed or {}), params.explosivesLeft)
    local total = H.rescore(params.targets or {}, params.placed or {}, placements, params.explosionBaseRange,
        params.explosionStatPercent, params.explosionAreaStatPercent, maxn, params.wellRelay)
    return { placements = placements, totalValue = total }
end
H.solve_chain = solve_chain

local function lands(v)
    return type(v) == "table" and v.ok == true and v.lands ~= false
end

local function repair(params, check, from, placed, p)
    local px, py = floor(p.x + 0.5), floor(p.y + 0.5)
    local fm = params.forbiddenModel
    local cells = {}
    for r = P.REPAIR_STEP, P.REPAIR_RADIUS, P.REPAIR_STEP do
        for dx = -r, r, P.REPAIR_STEP do
            for dy = -r, r, P.REPAIR_STEP do
                if math.max(math.abs(dx), math.abs(dy)) == r then cells[#cells + 1] = { x = px + dx, y = py + dy } end
            end
        end
    end
    local verdicts = check(cells, from, placed)
    if type(verdicts) ~= "table" then return nil end
    local best, bd
    for i, v in ipairs(verdicts) do
        local c = cells[i]
        if lands(v) and not (fm and fm.active and fm.reject(c.x, c.y, nil, nil)) then
            local d = dist_sq(c.x, c.y, px, py)
            if best == nil or d < bd then best, bd = c, d end
        end
    end
    return best
end

P.REPAIR_STEP = 4
P.REPAIR_RADIUS = 24

local function verify(params, plan)
    local check = params.checkCells
    local list = plan.placements
    if not check or #list == 0 then return plan end
    local placed = copy_list(params.placed)
    local from = params.origin
    local fixed = {}
    local repaired = 0
    for _, p in ipairs(list) do
        local f = { x = floor(from.x + 0.5), y = floor(from.y + 0.5) }
        local cell = { x = floor(p.x + 0.5), y = floor(p.y + 0.5) }
        local verdicts = check({ cell }, f, placed)
        if type(verdicts) ~= "table" then return plan end
        local use = cell
        if not lands(verdicts[1]) then
            use = repair(params, check, f, placed, p)
            if use == nil then break end
            repaired += 1
        end
        fixed[#fixed + 1] = { x = use.x, y = use.y, value = p.value, coveredTargetIds = p.coveredTargetIds }
        placed[#placed + 1] = { x = use.x, y = use.y }
        from = use
        H.maybe_yield(params)
    end
    local keep = #fixed
    if keep == #list and repaired == 0 then return plan end
    local merged = fixed
    local left = (params.explosivesLeft or 1) - keep
    if left > 0 then
        local sub = {}
        for k, v in pairs(params) do sub[k] = v end
        sub.placed = placed
        sub.explosivesLeft = left
        local rest = solve_chain(sub)
        for _, p in ipairs(rest.placements) do merged[#merged + 1] = p end
    end
    local maxn = H.max_explosives(#(params.placed or {}), params.explosivesLeft)
    local total = H.rescore(params.targets or {}, params.placed or {}, merged, params.explosionBaseRange,
        params.explosionStatPercent, params.explosionAreaStatPercent, maxn, params.wellRelay)
    H.annotate(params.targets or {}, params.placed or {}, merged, params.explosionBaseRange,
        params.explosionStatPercent, params.explosionAreaStatPercent, maxn, params.wellRelay)
    return { placements = merged, totalValue = total, verifiedPrefix = keep, repaired = repaired, rawCount = #list }
end

function P.solve_all(params)
    prepare(params)
    local algorithm = K.resolve(params.algorithm)
    local solver = K.is_full(algorithm) and K.solver(algorithm) or nil
    local result
    if solver == nil then
        result = solve_chain(params)
    else
        params.progressBase = 0
        params.progressSpan = 0.8
        local full = verify(params, solver(params))
        params.progressBase = 0.8
        params.progressSpan = 0.2
        params.yieldCounter.progress = math.max(params.yieldCounter.progress or 0, 0.8)
        local floor_plan = solve_chain(params)
        result = full.totalValue >= floor_plan.totalValue and full or floor_plan
        result.fullValue = full.totalValue
        result.greedyValue = floor_plan.totalValue
    end
    local fm = params.forbiddenModel
    result.algorithm = algorithm
    result.targets = params.targets or {}
    result.forbiddenModel = fm
    result.blockedByRelicBlacklist = fm ~= nil and fm.active and #result.placements == 0 and #(params.placed or {}) == 0
    return result
end

return P
