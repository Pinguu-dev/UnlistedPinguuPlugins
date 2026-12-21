local H = require("bot.expedition.helpers")
local C = require("bot.expedition.cells")
local Nav = require("bot.expedition.navgraph")

local floor = math.floor
local ceil = math.ceil
local sqrt = math.sqrt
local huge = math.huge
local lshift = bit32.lshift
local band = bit32.band
local bor = bit32.bor
local dist_sq = H.dist_sq
local placeable = H.check_placeable

local BACKFILL_WIDTH = 64
local DENSE_SCALE = 3

local function solve(params, shared)
    if params.origin == nil or params.placementRange == nil or params.explosionRange == nil or params.explosivesLeft ~= nil and params.explosivesLeft <= 0 then
        return H.empty_plan()
    end
    local targets = params.targets or {}
    if #targets == 0 then return H.empty_plan() end
    local base = params.progressBase or 0
    local span = params.progressSpan or 1
    local model
    if shared ~= nil and shared.model ~= nil then
        model = shared.model
    else
        local build_span = span * 0.5
        model = C.build(H.with_band(params, base, build_span))
        base += build_span
        span -= build_span
    end
    local fm = params.forbiddenModel
    local fm_relay = params.wellRelay or model.wellRelay
    local function rejects(cx, cy)
        return fm ~= nil and fm.active and fm.reject(cx, cy, fm_relay, nil)
    end
    local maxn = model.maxExplosives
    local N = params.explosivesLeft or 1
    local anchor_budget = params.anchorBudget or 14
    local cluster_bucket = params.clusterBucket or 100
    local origin = params.origin
    local placement_range = params.placementRange
    local explosion_range = params.explosionRange
    local explosion_sq = explosion_range * explosion_range
    local sep_sq = H.MIN_SEPARATION * H.MIN_SEPARATION
    local pctx = H.place_ctx(params)
    local function zero_words()
        return C.new_words(model)
    end
    local function nearest_placeable(ix, iy)
        local cx, cy = floor(ix + 0.5), floor(iy + 0.5)
        if placeable(pctx, cx, cy) and not rejects(cx, cy) then return cx, cy end
        local step = 2
        for r = 1, 60 do
            H.maybe_yield(params)
            local rr = r * step
            for dx = -rr, rr, step do
                for dy = -rr, rr, step do
                    if dx == -rr or dx == rr or dy == -rr or dy == rr then
                        local px, py = cx + dx, cy + dy
                        if placeable(pctx, px, py) and not rejects(px, py) then return px, py end
                    end
                end
            end
        end
        return nil
    end
    local function resolve_covering(tx, ty, rsq)
        local near = C.query_near(model, tx, ty)
        local bcx, bcy, bwords, bval = nil, nil, nil, -1
        for k = 1, #near do
            local c = model.cells[near[k]]
            if rsq >= dist_sq(c.cx, c.cy, tx, ty) and (bval < c.value or c.value == bval and (bcx > c.cx or c.cx == bcx and bcy > c.cy)) then
                bcx, bcy, bwords, bval = c.cx, c.cy, c.words, c.value
            end
        end
        if bcx ~= nil then return bcx, bcy, bwords end
        local px, py = nearest_placeable(tx, ty)
        if px == nil then return nil end
        return px, py, C.compute_words(model, px, py) or zero_words()
    end
    local anchors = {}
    local runes = {}
    for ti = 1, #targets do
        local t = targets[ti]
        if t.kind == "runeRemnant" then runes[#runes + 1] = t end
    end
    table.sort(runes, function(a, b)
        local av = H.reference_value(a, maxn)
        local bv = H.reference_value(b, maxn)
        if av ~= bv then return bv < av end
        if (a.id or 0) ~= (b.id or 0) then return (a.id or 0) < (b.id or 0) end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    local rune_count = #runes
    if anchor_budget < rune_count then rune_count = anchor_budget end
    for i = 1, rune_count do
        local rune = runes[i]
        local rsq = (explosion_range + (rune.size or 0)) ^ 2
        local cx, cy, words = resolve_covering(rune.x, rune.y, rsq)
        if cx ~= nil then
            anchors[#anchors + 1] = {
                harvestCost = 1, harvestValue = H.reference_value(rune, maxn),
                entryCx = cx, entryCy = cy, exitCx = cx, exitCy = cy, cells = { { cx = cx, cy = cy, words = words } },
            }
        end
        H.maybe_yield(params)
    end
    local cluster_slots = anchor_budget - #anchors
    if cluster_slots > 0 then
        local min_x, min_y = huge, huge
        for ti = 1, #targets do
            local t = targets[ti]
            if t.kind ~= "runeRemnant" then
                if min_x > t.x then min_x = t.x end
                if min_y > t.y then min_y = t.y end
            end
        end
        local buckets = {}
        local bucket_list = {}
        for ti = 1, #targets do
            local t = targets[ti]
            if t.kind ~= "runeRemnant" then
                local bx = floor((t.x - min_x) / cluster_bucket)
                local by = floor((t.y - min_y) / cluster_bucket)
                local col = buckets[bx]
                if col == nil then
                    col = {}
                    buckets[bx] = col
                end
                local bucket = col[by]
                if bucket == nil then
                    bucket = { value = 0, bx = bx, by = by, members = {} }
                    col[by] = bucket
                    bucket_list[#bucket_list + 1] = bucket
                end
                bucket.value += H.reference_value(t, maxn)
                bucket.members[#bucket.members + 1] = ti
            end
        end
        table.sort(bucket_list, function(a, b)
            if a.value ~= b.value then return a.value > b.value end
            if a.by ~= b.by then return a.by < b.by end
            return a.bx < b.bx
        end)
        local diagonal = cluster_bucket * sqrt(2)
        local cluster_cap = ceil(diagonal / placement_range) + 2
        for bi = 1, #bucket_list do
            if anchor_budget <= #anchors then break end
            local bucket = bucket_list[bi]
            local members = bucket.members
            local cap = cluster_cap
            if #members > cluster_cap * 2 then
                cap = cluster_cap * DENSE_SCALE
                if anchor_budget < cap then cap = anchor_budget end
            end
            local pool_seen, pool = {}, {}
            for mi = 1, #members do
                local t = targets[members[mi]]
                local rsq = (explosion_range + (t.size or 0)) ^ 2
                local near = C.query_near(model, t.x, t.y)
                for k = 1, #near do
                    local idx = near[k]
                    if not pool_seen[idx] and rsq >= dist_sq(model.cells[idx].cx, model.cells[idx].cy, t.x, t.y) then
                        pool_seen[idx] = true
                        pool[#pool + 1] = idx
                    end
                end
            end
            local member_covered = {}
            local picked = {}
            local picked_value = 0
            local picked_count = 0
            while picked_count < cap do
                local best_idx, best_gain, best_value, best_cx, best_cy = nil, 0, -1, nil, nil
                for pi = 1, #pool do
                    local c = model.cells[pool[pi]]
                    local ok = true
                    for qi = 1, picked_count do
                        local pc = picked[qi]
                        if explosion_sq >= dist_sq(c.cx, c.cy, pc.cx, pc.cy) then
                            ok = false
                            break
                        end
                    end
                    if ok then
                        local gain = 0
                        for mi = 1, #members do
                            local ti2 = members[mi]
                            if not member_covered[ti2] then
                                local t = targets[ti2]
                                local rsq = (explosion_range + (t.size or 0)) ^ 2
                                if rsq >= dist_sq(c.cx, c.cy, t.x, t.y) then gain += H.reference_value(t, maxn) end
                            end
                        end
                        if best_gain < gain or gain == best_gain and gain > 0 and (best_value < c.value or c.value == best_value and (best_cx > c.cx or c.cx == best_cx and best_cy > c.cy)) then
                            best_idx, best_gain, best_value, best_cx, best_cy = pool[pi], gain, c.value, c.cx, c.cy
                        end
                    end
                    if pi % 128 == 0 then H.maybe_yield(params) end
                end
                if best_idx == nil or best_gain <= 0 then break end
                local c = model.cells[best_idx]
                picked_count += 1
                picked[picked_count] = { cx = c.cx, cy = c.cy, words = c.words }
                picked_value += best_gain
                for mi = 1, #members do
                    local ti2 = members[mi]
                    if not member_covered[ti2] then
                        local t = targets[ti2]
                        local rsq = (explosion_range + (t.size or 0)) ^ 2
                        if rsq >= dist_sq(c.cx, c.cy, t.x, t.y) then member_covered[ti2] = true end
                    end
                end
            end
            if picked_count > 0 then
                anchors[#anchors + 1] = {
                    harvestValue = picked_value, harvestCost = picked_count,
                    entryCx = picked[1].cx, entryCy = picked[1].cy,
                    exitCx = picked[picked_count].cx, exitCy = picked[picked_count].cy, cells = picked,
                }
            end
            H.maybe_yield(params)
        end
    end
    local A = #anchors
    if A == 0 then return H.empty_plan() end
    local sources = { origin }
    for i = 1, A do sources[i + 1] = { x = anchors[i].exitCx, y = anchors[i].exitCy } end
    local nav_span = span * 0.3
    local graph = Nav.build(H.with_band(params, base, nav_span), sources)
    base += nav_span
    span -= nav_span
    local bridge = {}
    for i = 0, A do bridge[i] = {} end
    for j = 1, A do
        local ex, ey = anchors[j].entryCx, anchors[j].entryCy
        local h0 = Nav.hops(graph, 1, ex, ey)
        bridge[0][j] = h0 == huge and huge or h0 > 1 and h0 - 1 or 0
        for i = 1, A do
            if i == j then
                bridge[i][j] = huge
            else
                local h = Nav.hops(graph, i + 1, ex, ey)
                bridge[i][j] = h == huge and huge or h > 1 and h - 1 or 0
            end
        end
    end
    local pow2idx = {}
    for j = 1, A do pow2idx[lshift(1, j - 1)] = j end
    local function held_karp()
        local full = lshift(1, A)
        local full_value = { [0] = 0 }
        for S = 1, full - 1 do
            local low = band(S, -S)
            full_value[S] = full_value[S - low] + anchors[pow2idx[low]].harvestValue
        end
        local dp = {}
        for j = 1, A do
            local c = bridge[0][j] + anchors[j].harvestCost
            if c <= N then
                local S = lshift(1, j - 1)
                local row = dp[S]
                if row == nil then
                    row = {}
                    dp[S] = row
                end
                row[j] = c
            end
        end
        for S = 1, full - 1 do
            local row = dp[S]
            if row ~= nil then
                for last = 1, A do
                    local cost = row[last]
                    if cost ~= nil then
                        for j = 1, A do
                            local jbit = lshift(1, j - 1)
                            if band(S, jbit) == 0 then
                                local bc = bridge[last][j]
                                if bc ~= huge then
                                    local nc = cost + bc + anchors[j].harvestCost
                                    if nc <= N then
                                        local nS = bor(S, jbit)
                                        local nrow = dp[nS]
                                        if nrow == nil then
                                            nrow = {}
                                            dp[nS] = nrow
                                        end
                                        if nrow[j] == nil or nc < nrow[j] then nrow[j] = nc end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if band(S, 63) == 0 then H.maybe_yield(params, base + span * 0.7 * (S / full)) end
        end
        local best_s, best_last, best_val, best_cost = nil, nil, -1, nil
        for S = 1, full - 1 do
            local row = dp[S]
            if row ~= nil then
                local v = full_value[S]
                for last = 1, A do
                    local cost = row[last]
                    if cost ~= nil and (best_val < v or v == best_val and (cost < best_cost or cost == best_cost and (S < best_s or S == best_s and last < best_last))) then
                        best_s, best_last, best_val, best_cost = S, last, v, cost
                    end
                end
            end
            if band(S, 1023) == 0 then H.maybe_yield(params) end
        end
        local seq = {}
        if best_s == nil then return seq end
        local S, last = best_s, best_last
        while S ~= 0 do
            seq[#seq + 1] = last
            local prev_s = S - lshift(1, last - 1)
            if prev_s == 0 then break end
            local target = dp[S][last] - anchors[last].harvestCost
            local best_prev
            for prev = 1, A do
                local pc = dp[prev_s][prev]
                if pc ~= nil and pc + bridge[prev][last] == target and (best_prev == nil or pc < dp[prev_s][best_prev] or pc == dp[prev_s][best_prev] and prev < best_prev) then
                    best_prev = prev
                end
            end
            last = best_prev
            S = prev_s
        end
        for i = 1, floor(#seq / 2) do
            seq[i], seq[#seq - i + 1] = seq[#seq - i + 1], seq[i]
        end
        return seq
    end
    local base_placed = params.placed and #params.placed or 0
    local placed_cov = zero_words()
    if params.placed ~= nil then
        for i = 1, #params.placed do
            local p = params.placed[i]
            local w = C.compute_words(model, p.x, p.y)
            if w ~= nil then C.or_into(model, placed_cov, w) end
        end
    end
    local init_value
    if model.hasDynamicValues then
        init_value = H.chain_value(targets, params.placed, {}, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, maxn)
    else
        init_value = C.total(model, placed_cov)
    end
    local placed, coverage, placements
    local function budget_left()
        return N - (#placed - base_placed)
    end
    local function overlaps_placed(cx, cy)
        for i = 1, #placed do
            local p = placed[i]
            local dx, dy = cx - p.x, cy - p.y
            if dx * dx + dy * dy <= sep_sq then return true end
        end
        return false
    end
    local function emit(cx, cy, words)
        if rejects(cx, cy) then return end
        local marginal = C.marginal(model, words, coverage, #placed)
        local new_cov = zero_words()
        C.or_into(model, new_cov, coverage)
        C.or_into(model, new_cov, words)
        local ids = C.covered_ids(model, targets, coverage, new_cov)
        coverage = new_cov
        placements[#placements + 1] = { x = cx, y = cy, value = marginal, coveredTargetIds = ids }
        placed[#placed + 1] = { x = cx, y = cy }
    end
    local function ring_search(ix, iy)
        local last = placed[#placed] or origin
        local rset = H.reach_of(params, last.x, last.y)
        local cx0, cy0 = floor(ix + 0.5), floor(iy + 0.5)
        local step = 4
        local max_r = ceil(placement_range / step)
        for r = 1, max_r do
            H.maybe_yield(params)
            local rr = r * step
            for dx = -rr, rr, step do
                for dy = -rr, rr, step do
                    if dx == -rr or dx == rr or dy == -rr or dy == rr then
                        local cx, cy = cx0 + dx, cy0 + dy
                        if H.reachable(rset, cx, cy) and not overlaps_placed(cx, cy) and placeable(pctx, cx, cy) and not rejects(cx, cy) then
                            return cx, cy, C.compute_words(model, cx, cy) or zero_words()
                        end
                    end
                end
            end
        end
        return nil
    end
    local cover_radius = params.bridgeCoverRadius or explosion_range * 1.5
    local cover_sq = cover_radius * cover_radius
    local function snap_bridge(node_x, node_y)
        local last = placed[#placed] or origin
        local rset = H.reach_of(params, last.x, last.y)
        local cov_cx, cov_cy, cov_words, cov_m, cov_d = nil, nil, nil, 0, nil
        local pro_cx, pro_cy, pro_words, pro_d = nil, nil, nil, huge
        local function consider(cx, cy, words)
            local cdx, cdy = cx - node_x, cy - node_y
            local d = cdx * cdx + cdy * cdy
            if d < pro_d or d == pro_d and (cx < pro_cx or cx == pro_cx and cy < pro_cy) then
                pro_cx, pro_cy, pro_words, pro_d = cx, cy, words, d
            end
            if d <= cover_sq then
                local m = C.marginal(model, words, coverage, #placed)
                if m > cov_m or m == cov_m and m > 0 and (d < cov_d or d == cov_d and (cx < cov_cx or cx == cov_cx and cy < cov_cy)) then
                    cov_cx, cov_cy, cov_words, cov_m, cov_d = cx, cy, words, m, d
                end
            end
        end
        local ncx, ncy = floor(node_x + 0.5), floor(node_y + 0.5)
        if H.reachable(rset, ncx, ncy) and not overlaps_placed(ncx, ncy) and placeable(pctx, ncx, ncy) and not rejects(ncx, ncy) then
            consider(ncx, ncy, C.compute_words(model, ncx, ncy) or zero_words())
        end
        local near = C.query_near(model, node_x, node_y)
        for k = 1, #near do
            local c = model.cells[near[k]]
            if H.reachable(rset, c.cx, c.cy) and not overlaps_placed(c.cx, c.cy) then consider(c.cx, c.cy, c.words) end
        end
        if cov_cx ~= nil then return cov_cx, cov_cy, cov_words end
        if pro_cx ~= nil then return pro_cx, pro_cy, pro_words end
        return ring_search(node_x, node_y)
    end
    local function bridge_along(path)
        for k = 2, #path - 1 do
            if budget_left() <= 0 then return true end
            local node = path[k]
            local cx, cy, words = snap_bridge(node.x, node.y)
            if cx == nil then return false end
            emit(cx, cy, words)
            H.maybe_yield(params)
        end
        return true
    end
    local function place_harvest(cell)
        if budget_left() <= 0 then return end
        local last = placed[#placed] or origin
        local rset = H.reach_of(params, last.x, last.y)
        if H.reachable(rset, cell.cx, cell.cy) and not overlaps_placed(cell.cx, cell.cy) then
            emit(cell.cx, cell.cy, cell.words)
            return
        end
        local cx, cy, words = ring_search(cell.cx, cell.cy)
        if cx ~= nil then emit(cx, cy, words) end
    end
    local function anchor_covered(anchor)
        for h = 1, #anchor.cells do
            if C.marginal(model, anchor.cells[h].words, coverage, #placed) > 0 then return false end
        end
        return true
    end
    local function greedy_backfill()
        local budget = budget_left()
        if budget <= 0 then return end
        local function copy_cov(src)
            local dst = {}
            for w = 1, model.wordCount do dst[w] = src[w] end
            return dst
        end
        local function branch_overlaps(seq, cx, cy)
            for i = 1, #seq do
                local p = seq[i]
                local dx, dy = cx - p.x, cy - p.y
                if dx * dx + dy * dy <= sep_sq then return true end
            end
            return false
        end
        local function better(a, b)
            if a.value ~= b.value then return a.value > b.value end
            if a.tailX ~= b.tailX then return a.tailX < b.tailX end
            if a.tailY ~= b.tailY then return a.tailY < b.tailY end
            for i = 1, #a.seq do
                local pa, pb = a.seq[i], b.seq[i]
                if pa.x ~= pb.x then return pa.x < pb.x end
                if pa.y ~= pb.y then return pa.y < pb.y end
            end
            return false
        end
        local last = placed[#placed] or origin
        local states = { { value = 0, tailX = last.x, tailY = last.y, coverage = copy_cov(coverage), seq = {} } }
        local best_state
        for _ = 1, budget do
            local next_states = {}
            for si = 1, #states do
                local s = states[si]
                local rset = H.reach_of(params, s.tailX, s.tailY)
                local near = C.query_near(model, s.tailX, s.tailY)
                for k = 1, #near do
                    local c = model.cells[near[k]]
                    local cx, cy = c.cx, c.cy
                    if H.reachable(rset, cx, cy) and not overlaps_placed(cx, cy) and not branch_overlaps(s.seq, cx, cy) and placeable(pctx, cx, cy) and not rejects(cx, cy) then
                        local depth = #s.seq
                        local m = C.marginal(model, c.words, s.coverage, #placed + depth)
                        if m > 0 then
                            local new_cov = copy_cov(s.coverage)
                            C.or_into(model, new_cov, c.words)
                            local new_seq = {}
                            for i = 1, depth do new_seq[i] = s.seq[i] end
                            new_seq[depth + 1] = { x = cx, y = cy, words = c.words }
                            next_states[#next_states + 1] = { tailX = cx, tailY = cy, coverage = new_cov, value = s.value + m, seq = new_seq }
                        end
                    end
                    if k % 256 == 0 then H.maybe_yield(params) end
                end
                H.maybe_yield(params)
            end
            if #next_states == 0 then break end
            H.sort(next_states, better, params)
            if #next_states > BACKFILL_WIDTH then
                for i = BACKFILL_WIDTH + 1, #next_states do next_states[i] = nil end
            end
            states = next_states
            if best_state == nil or better(states[1], best_state) then best_state = states[1] end
        end
        if best_state ~= nil then
            for i = 1, #best_state.seq do
                local p = best_state.seq[i]
                emit(p.x, p.y, p.words)
            end
        end
    end
    local function materialize(seq)
        placed = {}
        if params.placed ~= nil then
            for i = 1, #params.placed do placed[i] = params.placed[i] end
        end
        coverage = zero_words()
        C.or_into(model, coverage, placed_cov)
        placements = {}
        local prev_src = 1
        for s = 1, #seq do
            local anchor = anchors[seq[s]]
            if budget_left() > 0 and not anchor_covered(anchor) then
                local path = Nav.path_from(graph, prev_src, anchor.entryCx, anchor.entryCy)
                if #path == 0 then return false, s > 1 and seq[s - 1] or 0, seq[s] end
                local need = (#path > 2 and #path - 2 or 0) + #anchor.cells
                if need <= budget_left() then
                    if not bridge_along(path) then return false, s > 1 and seq[s - 1] or 0, seq[s] end
                    for h = 1, #anchor.cells do place_harvest(anchor.cells[h]) end
                    prev_src = seq[s] + 1
                end
            end
            H.maybe_yield(params, base + span * (0.7 + 0.3 * (s / #seq)))
        end
        greedy_backfill()
        return true
    end
    local retries = 0
    while true do
        local seq = held_karp()
        if #seq == 0 then
            placed = {}
            coverage = zero_words()
            C.or_into(model, coverage, placed_cov)
            placements = {}
            break
        end
        local ok, prev_anchor, fail_anchor = materialize(seq)
        if ok then break end
        retries += 1
        if fail_anchor ~= nil then
            if A < retries then
                for i = 0, A do bridge[i][fail_anchor] = huge end
            else
                bridge[prev_anchor][fail_anchor] = huge
            end
        end
    end
    local total
    if model.hasDynamicValues or model.wellRelay.hasWells then
        total = H.rescore(targets, params.placed, placements, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, maxn, params.wellRelay or model.wellRelay)
    else
        total = C.total(model, coverage) - init_value
    end
    return { placements = placements, totalValue = total }
end

return solve
