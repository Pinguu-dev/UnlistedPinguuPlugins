local H = require("bot.expedition.helpers")
local C = require("bot.expedition.cells")
local orienteering = require("bot.expedition.algorithms.orienteering")
local beamplus = require("bot.expedition.algorithms.beamplus")
local beamdp = require("bot.expedition.algorithms.beamdp")

local exp = math.exp
local huge = math.huge
local band = bit32.band
local bxor = bit32.bxor
local lshift = bit32.lshift
local rshift = bit32.rshift

local function make_rng(seed)
    local state = band(seed or 2654435769, 2147483647)
    if state == 0 then state = 439041101 end
    local function next_u31()
        state = band(bxor(state, lshift(state, 13)), 2147483647)
        state = band(bxor(state, rshift(state, 11)), 2147483647)
        state = band(bxor(state, lshift(state, 5)), 2147483647)
        return state
    end
    return {
        next_float = function() return next_u31() / 2147483648 end,
        next_int = function(n) return next_u31() % n end,
    }
end

local PROGRESS_BANDS = {
    { "candidateCells", 0.06 }, { "beamDP", 0.14 }, { "beamPlusBudgeted", 0.25 },
    { "greedyGrid", 0.03 }, { "orienteering", 0.05 }, { "saLoop", 0.47 },
}
local V2 = { periodicReheat = true, adaptiveWeights = true, regionBeam = false, regimeAllocation = true, multiSeedPolish = true }
local REGION_BEAM_WIDTH = 50
local REGION_BEAM_STEP_CAP = REGION_BEAM_WIDTH * 4
local REGION_DISC_MULT = 1.5
local ADAPTIVE_WEIGHT_PERIOD = 100
local ADAPTIVE_WEIGHT_REACT = 0.5
local SCORE_IMPROVED_BEST = 3
local SCORE_ACCEPTED = 1
local REHEAT_PERIOD = 500
local REHEAT_STAGNANT = 200
local REHEAT_FRACTION = 0.3
local XOR_DISTINCT_THRESHOLD = 5
local MULTI_SEED_XOR_CONST = 1519074429
local REGION_BEAM_MIN_WORDS = 6
local MULTI_SEED_MIN_QUAL_FRAC = 0.85

local function phase_bands(pbase, pspan)
    local bands = {}
    local cum = 0
    for i = 1, #PROGRESS_BANDS do
        local name, weight = PROGRESS_BANDS[i][1], PROGRESS_BANDS[i][2]
        bands[name] = { base = pbase + pspan * cum, span = pspan * weight }
        cum += weight
    end
    return bands
end

local function sub_band(band_, idx, count)
    local span = band_.span / count
    return { base = band_.base + span * (idx - 1), span = span }
end

local function solve(params)
    if params.origin == nil or params.placementRange == nil or params.explosionRange == nil or params.explosionBaseRange == nil or params.explosionStatPercent == nil or params.explosivesLeft ~= nil and params.explosivesLeft <= 0 then
        return H.empty_plan()
    end
    local targets = params.targets or {}
    if #targets == 0 then return H.empty_plan() end
    local bands = phase_bands(params.progressBase or 0, params.progressSpan or 1)
    local function phase_params(b)
        local c = {}
        for k, v in pairs(params) do c[k] = v end
        c.algorithm = nil
        c.progressBase = b.base
        c.progressSpan = b.span
        return c
    end
    local model = C.build(phase_params(bands.candidateCells))
    local rng = make_rng(params.rngSeed or 2654435769)
    local N = params.explosivesLeft or 1
    local max_iterations = params.maxIterations or 2500
    local pre_placed = params.placed or {}
    local pre_count = #pre_placed
    local origin = params.origin
    local sep_sq = H.MIN_SEPARATION * H.MIN_SEPARATION
    local cells = model.cells
    local function zero_words()
        return C.new_words(model)
    end
    local function words_at(x, y)
        return C.compute_words(model, x, y) or zero_words()
    end
    local function reach_at(x, y)
        return H.reach_of(params, x, y)
    end
    local placed_cov = zero_words()
    for i = 1, #pre_placed do
        local w = C.compute_words(model, pre_placed[i].x, pre_placed[i].y)
        if w ~= nil then C.or_into(model, placed_cov, w) end
    end
    local init_value
    if model.hasDynamicValues then
        init_value = H.chain_value(targets, pre_placed, {}, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, model.maxExplosives)
    else
        init_value = C.total(model, placed_cov)
    end
    local beam_params = phase_params(bands.beamDP)
    beam_params.beamWidth = nil
    local beam_seed = beamdp(beam_params)
    local bp_params = phase_params(bands.beamPlusBudgeted)
    bp_params.beamWidth = nil
    local bp_seed = beamplus(bp_params)
    local greedy_seed = H.solve_chain(phase_params(bands.greedyGrid))
    local ori_band = bands.orienteering
    local ori_seed = orienteering(phase_params(sub_band(ori_band, 1, 4)), { model = model })
    local ori_seed2
    for idx, radius in ipairs({ 70, 100, 130 }) do
        local alt_params = phase_params(sub_band(ori_band, idx + 1, 4))
        alt_params.bridgeCoverRadius = radius
        local alt = orienteering(alt_params, { model = model })
        if alt.totalValue > ori_seed.totalValue then
            ori_seed2 = ori_seed
            ori_seed = alt
        elseif ori_seed2 == nil or alt.totalValue > ori_seed2.totalValue then
            ori_seed2 = alt
        end
    end
    local incumbent = ori_seed
    if beam_seed.totalValue > incumbent.totalValue then incumbent = beam_seed end
    if bp_seed.totalValue > incumbent.totalValue then incumbent = bp_seed end
    if greedy_seed.totalValue > incumbent.totalValue then incumbent = greedy_seed end
    local function to_chain(placements)
        local chain = {}
        for i = 1, #placements do
            local p = placements[i]
            chain[i] = { x = p.x, y = p.y, words = words_at(p.x, p.y) }
        end
        return chain
    end
    local function coverage_of(chain)
        local cov = zero_words()
        C.or_into(model, cov, placed_cov)
        for i = 1, #chain do C.or_into(model, cov, chain[i].words) end
        return cov
    end
    local function points_of(chain)
        local pts = {}
        for i = 1, #chain do pts[i] = { x = chain[i].x, y = chain[i].y } end
        return pts
    end
    local function value_of(chain)
        if model.hasDynamicValues then
            return H.chain_value(targets, pre_placed, points_of(chain), params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, model.maxExplosives)
        end
        return C.total(model, coverage_of(chain))
    end
    local function score_of(chain)
        return value_of(chain) - init_value
    end
    local function feasible(chain)
        local K = #chain
        if K > N then return false end
        local px, py = origin.x, origin.y
        for i = 1, K do
            local c = chain[i]
            if not H.reachable(reach_at(px, py), c.x, c.y) then return false end
            px, py = c.x, c.y
        end
        for i = 1, K do
            local ci = chain[i]
            for j = i + 1, K do
                local cj = chain[j]
                local dx, dy = ci.x - cj.x, ci.y - cj.y
                if dx * dx + dy * dy <= sep_sq then return false end
            end
        end
        return true
    end
    local function too_close(cx, cy, chain, except)
        for j = 1, #chain do
            if j ~= except then
                local dx, dy = cx - chain[j].x, cy - chain[j].y
                if dx * dx + dy * dy <= sep_sq then return true end
            end
        end
        return false
    end
    local chain = to_chain(incumbent.placements)
    local cur_score = score_of(chain)
    local function snapshot(src)
        local copy = {}
        for i = 1, #src do copy[i] = src[i] end
        return copy
    end
    local function op_shift()
        local K = #chain
        if K == 0 then return nil end
        local i = rng.next_int(K) + 1
        local px = i > 1 and chain[i - 1].x or origin.x
        local py = i > 1 and chain[i - 1].y or origin.y
        local has_next = i < K
        local nx = has_next and chain[i + 1].x or 0
        local ny = has_next and chain[i + 1].y or 0
        local without = zero_words()
        C.or_into(model, without, placed_cov)
        for j = 1, K do
            if j ~= i then C.or_into(model, without, chain[j].words) end
        end
        local placed_n = pre_count + i - 1
        local pred = reach_at(px, py)
        local succ
        if has_next then succ = reach_at(nx, ny) end
        local near = C.query_near(model, chain[i].x, chain[i].y)
        local bcx, bcy, bwords, bgain = nil, nil, nil, -1
        for k = 1, #near do
            if k % 256 == 0 then H.maybe_yield(params) end
            local c = cells[near[k]]
            if H.reachable(pred, c.cx, c.cy) then
                local ok_next = true
                if has_next then ok_next = H.reachable(succ, c.cx, c.cy) end
                if ok_next and not too_close(c.cx, c.cy, chain, i) then
                    local g = C.marginal(model, c.words, without, placed_n)
                    if bgain < g or g == bgain and (bcx == nil or bcx > c.cx or c.cx == bcx and bcy > c.cy) then
                        bcx, bcy, bwords, bgain = c.cx, c.cy, c.words, g
                    end
                end
            end
        end
        if bcx == nil then return nil end
        local trial = snapshot(chain)
        trial[i] = { x = bcx, y = bcy, words = bwords }
        return trial, score_of(trial)
    end
    local function op_two_opt()
        local K = #chain
        if K < 3 then return nil end
        local i = rng.next_int(K) + 1
        local j = rng.next_int(K) + 1
        if i == j then return nil end
        if j < i then i, j = j, i end
        local bx = i > 1 and chain[i - 1].x or origin.x
        local by = i > 1 and chain[i - 1].y or origin.y
        if not H.reachable(reach_at(bx, by), chain[j].x, chain[j].y) then return nil end
        if j < K and not H.reachable(reach_at(chain[j + 1].x, chain[j + 1].y), chain[i].x, chain[i].y) then return nil end
        local trial = {}
        for k = 1, i - 1 do trial[k] = chain[k] end
        for k = j, i, -1 do trial[#trial + 1] = chain[k] end
        for k = j + 1, K do trial[#trial + 1] = chain[k] end
        return trial, cur_score
    end
    local function best_extension(hx, hy, ch, run_cov)
        local placed_n = pre_count + #ch
        local head = reach_at(hx, hy)
        local near = C.query_near(model, hx, hy)
        local best_c, best_m = nil, 0
        for k = 1, #near do
            if k % 256 == 0 then H.maybe_yield(params) end
            local c = cells[near[k]]
            if H.reachable(head, c.cx, c.cy) and not too_close(c.cx, c.cy, ch, 0) then
                local m = C.marginal(model, c.words, run_cov, placed_n)
                if best_m < m or m == best_m and m > 0 and best_c ~= nil and (c.cx < best_c.cx or c.cx == best_c.cx and c.cy < best_c.cy) then
                    best_c, best_m = c, m
                end
            end
        end
        return best_c
    end
    local function op_remove_reinvest()
        local K = #chain
        if K < 2 then return nil end
        local total = value_of(chain)
        local worst_idx, worst_m = nil, huge
        for i = 1, K do
            local reduced = {}
            for j = 1, K do
                if j ~= i then reduced[#reduced + 1] = chain[j] end
            end
            local marginal = total - value_of(reduced)
            H.maybe_yield(params)
            if marginal < worst_m then worst_idx, worst_m = i, marginal end
        end
        if worst_idx == nil then return nil end
        if worst_idx < K then
            local pj = worst_idx > 1 and chain[worst_idx - 1] or origin
            local nx = chain[worst_idx + 1]
            if not H.reachable(reach_at(pj.x, pj.y), nx.x, nx.y) then return nil end
        end
        local trial = {}
        for j = 1, K do
            if j ~= worst_idx then trial[#trial + 1] = chain[j] end
        end
        local tail = trial[#trial] or origin
        local add = best_extension(tail.x, tail.y, trial, coverage_of(trial))
        if add ~= nil then trial[#trial + 1] = { x = add.cx, y = add.cy, words = add.words } end
        return trial, score_of(trial)
    end
    local function rebuild_path(sx, sy, ex, ey, has_end, max_new, kept)
        local run_cov = coverage_of(kept)
        local new_cells = {}
        local hx, hy = sx, sy
        for _ = 1, max_new do
            local placed_n = pre_count + #kept + #new_cells
            local head = reach_at(hx, hy)
            if has_end and H.reachable(head, ex, ey) then break end
            local cur_end = has_end and (ex - hx) * (ex - hx) + (ey - hy) * (ey - hy) or 0
            local near = C.query_near(model, hx, hy)
            local best_c, best_m, best_d = nil, -1, huge
            for k = 1, #near do
                if k % 256 == 0 then H.maybe_yield(params) end
                local c = cells[near[k]]
                if H.reachable(head, c.cx, c.cy) and not too_close(c.cx, c.cy, kept, 0) then
                    local conflict = false
                    for n = 1, #new_cells do
                        local nc = new_cells[n]
                        local dx, dy = c.cx - nc.x, c.cy - nc.y
                        if dx * dx + dy * dy <= sep_sq then
                            conflict = true
                            break
                        end
                    end
                    if not conflict then
                        local to_end = has_end and (c.cx - ex) * (c.cx - ex) + (c.cy - ey) * (c.cy - ey) or 0
                        if not has_end or to_end < cur_end then
                            local m = C.marginal(model, c.words, run_cov, placed_n)
                            if best_m < m or m == best_m and (to_end < best_d or to_end == best_d and (best_c == nil or c.cx < best_c.cx or c.cx == best_c.cx and c.cy < best_c.cy)) then
                                best_c, best_m, best_d = c, m, to_end
                            end
                        end
                    end
                end
            end
            if best_c == nil then break end
            new_cells[#new_cells + 1] = { x = best_c.cx, y = best_c.cy, words = best_c.words }
            C.or_into(model, run_cov, best_c.words)
            hx, hy = best_c.cx, best_c.cy
        end
        if has_end and not H.reachable(reach_at(hx, hy), ex, ey) then return nil end
        return new_cells
    end
    local function op_destroy_rebuild()
        local K = #chain
        if K < 2 then return nil end
        local k = 1 + rng.next_int(3)
        if K < k then k = K end
        local i = 1 + rng.next_int(K - k + 1)
        local sx = i > 1 and chain[i - 1].x or origin.x
        local sy = i > 1 and chain[i - 1].y or origin.y
        local has_end = K >= i + k
        local ex = has_end and chain[i + k].x or 0
        local ey = has_end and chain[i + k].y or 0
        local kept = {}
        for j = 1, K do
            if j < i or j >= i + k then kept[#kept + 1] = chain[j] end
        end
        local max_new = k + (N - K)
        if max_new < 1 then max_new = 1 end
        local rebuilt = rebuild_path(sx, sy, ex, ey, has_end, max_new, kept)
        if rebuilt == nil then return nil end
        local trial = {}
        for j = 1, i - 1 do trial[#trial + 1] = chain[j] end
        for n = 1, #rebuilt do trial[#trial + 1] = rebuilt[n] end
        for j = i + k, K do trial[#trial + 1] = chain[j] end
        return trial, score_of(trial)
    end
    local function op_insert_detour()
        local K = #chain
        if K >= N then return nil end
        local cov = coverage_of(chain)
        local edge = rng.next_int(K + 1)
        local px = edge > 0 and chain[edge].x or origin.x
        local py = edge > 0 and chain[edge].y or origin.y
        local has_next = edge < K
        local nx = has_next and chain[edge + 1].x or 0
        local ny = has_next and chain[edge + 1].y or 0
        local near = C.query_near(model, px, py)
        local placed_n = pre_count + edge
        local pred = reach_at(px, py)
        local succ
        if has_next then succ = reach_at(nx, ny) end
        local best_c, best_m = nil, 0
        for k = 1, #near do
            if k % 256 == 0 then H.maybe_yield(params) end
            local c = cells[near[k]]
            if H.reachable(pred, c.cx, c.cy) then
                local ok_next = true
                if has_next then ok_next = H.reachable(succ, c.cx, c.cy) end
                if ok_next and not too_close(c.cx, c.cy, chain, 0) then
                    local m = C.marginal(model, c.words, cov, placed_n)
                    if best_m < m or m == best_m and m > 0 and best_c ~= nil and (c.cx < best_c.cx or c.cx == best_c.cx and c.cy < best_c.cy) then
                        best_c, best_m = c, m
                    end
                end
            end
        end
        if best_c == nil then return nil end
        local trial = {}
        for j = 1, edge do trial[#trial + 1] = chain[j] end
        trial[#trial + 1] = { x = best_c.cx, y = best_c.cy, words = best_c.words }
        for j = edge + 1, K do trial[#trial + 1] = chain[j] end
        return trial, score_of(trial)
    end
    local function op_region_beam()
        local K = #chain
        if K == 0 then return nil end
        local pivot = rng.next_int(K) + 1
        local pvx, pvy = chain[pivot].x, chain[pivot].y
        local disc = REGION_DISC_MULT * params.placementRange
        local disc_sq = disc * disc
        local first_in, last_in = K + 1, 0
        for j = 1, K do
            local dx, dy = chain[j].x - pvx, chain[j].y - pvy
            if disc_sq >= dx * dx + dy * dy then
                if j < first_in then first_in = j end
                if last_in < j then last_in = j end
            end
        end
        if last_in == 0 then return nil end
        local pre = {}
        for j = 1, first_in - 1 do pre[#pre + 1] = chain[j] end
        local post = {}
        for j = last_in + 1, K do post[#post + 1] = chain[j] end
        local max_new = N - #pre - #post
        if max_new < 0 then return nil end
        local hx = #pre > 0 and pre[#pre].x or origin.x
        local hy = #pre > 0 and pre[#pre].y or origin.y
        local has_end = #post > 0
        local ex = has_end and post[1].x or 0
        local ey = has_end and post[1].y or 0
        local init_cov = zero_words()
        C.or_into(model, init_cov, placed_cov)
        for j = 1, #pre do C.or_into(model, init_cov, pre[j].words) end
        local beam = { { val = 0, path = {}, cov = init_cov, x = hx, y = hy } }
        for _ = 1, max_new do
            local nxt = {}
            for si = 1, #beam do
                local s = beam[si]
                local terminal = false
                if has_end and H.reachable(reach_at(s.x, s.y), ex, ey) then
                    nxt[#nxt + 1] = s
                    terminal = true
                end
                if not terminal then
                    local hr = reach_at(s.x, s.y)
                    local near = C.query_near(model, s.x, s.y)
                    local placed_n = pre_count + #pre + #s.path
                    for k = 1, #near do
                        if k % 256 == 0 then H.maybe_yield(params) end
                        local c = cells[near[k]]
                        if H.reachable(hr, c.cx, c.cy) then
                            local ok = not too_close(c.cx, c.cy, pre, 0)
                            if ok then
                                for q = 1, #s.path do
                                    local pc = s.path[q]
                                    local dx, dy = c.cx - pc.x, c.cy - pc.y
                                    if dx * dx + dy * dy <= sep_sq then
                                        ok = false
                                        break
                                    end
                                end
                            end
                            ok = ok and not too_close(c.cx, c.cy, post, 0)
                            if ok then
                                local m = C.marginal(model, c.words, s.cov, placed_n)
                                if m > 0 then
                                    local nc = C.new_words(model)
                                    C.or_into(model, nc, s.cov)
                                    C.or_into(model, nc, c.words)
                                    local np = {}
                                    for q = 1, #s.path do np[q] = s.path[q] end
                                    np[#np + 1] = { x = c.cx, y = c.cy, words = c.words }
                                    nxt[#nxt + 1] = { path = np, cov = nc, x = c.cx, y = c.cy, val = s.val + m }
                                    if #nxt >= REGION_BEAM_STEP_CAP then break end
                                end
                            end
                        end
                    end
                end
                if #nxt >= REGION_BEAM_STEP_CAP then break end
            end
            if #nxt == 0 then break end
            table.sort(nxt, function(a, b)
                if a.val ~= b.val then return a.val > b.val end
                if a.x ~= b.x then return a.x < b.x end
                return a.y < b.y
            end)
            while #nxt > REGION_BEAM_WIDTH do nxt[#nxt] = nil end
            beam = nxt
        end
        local best
        for si = 1, #beam do
            local s = beam[si]
            local can_end = not has_end
            if has_end then can_end = H.reachable(reach_at(s.x, s.y), ex, ey) end
            if can_end and (best == nil or s.val > best.val or s.val == best.val and (s.x < best.x or s.x == best.x and s.y < best.y)) then best = s end
        end
        if best == nil then return nil end
        local trial = {}
        for j = 1, #pre do trial[#trial + 1] = pre[j] end
        for j = 1, #best.path do trial[#trial + 1] = best.path[j] end
        for j = 1, #post do trial[#trial + 1] = post[j] end
        if not feasible(trial) then return nil end
        return trial, score_of(trial)
    end
    local OPS = { op_shift, op_destroy_rebuild, op_remove_reinvest, op_insert_detour, op_two_opt }
    local region_idx
    if V2.regionBeam and model.wordCount >= REGION_BEAM_MIN_WORDS then
        OPS[#OPS + 1] = op_region_beam
        region_idx = #OPS
    end
    local weights, scores, counts = {}, {}, {}
    local function reset_weights()
        for i = 1, #OPS do
            weights[i] = i == region_idx and 0.1 or 1
            scores[i] = 0
            counts[i] = 0
        end
    end
    reset_weights()
    local function select_op()
        local total = 0
        for i = 1, #OPS do total += weights[i] end
        local r = rng.next_float() * total
        local cum = 0
        for i = 1, #OPS do
            cum += weights[i]
            if r <= cum then return i end
        end
        return #OPS
    end
    local function update_weights()
        for i = 1, #OPS do
            if counts[i] > 0 then
                local perf = scores[i] / counts[i]
                weights[i] = weights[i] * (1 - ADAPTIVE_WEIGHT_REACT) + perf * ADAPTIVE_WEIGHT_REACT
                if weights[i] < 0.01 then weights[i] = 0.01 end
            end
            scores[i] = 0
            counts[i] = 0
        end
    end
    local function seeds_distinct(c1, c2)
        local cov1, cov2 = coverage_of(c1), coverage_of(c2)
        local bits = 0
        for w = 1, model.wordCount do
            local x = bxor(cov1[w], cov2[w])
            while x ~= 0 do
                bits += 1
                if bits >= XOR_DISTINCT_THRESHOLD then return true end
                x = band(x, x - 1)
            end
        end
        return false
    end
    local seed_scores = { beam_seed.totalValue, bp_seed.totalValue, ori_seed.totalValue, greedy_seed.totalValue }
    local best_seed_val, worst_seed_val = 0, huge
    for i = 1, #seed_scores do
        local sv = seed_scores[i]
        if best_seed_val < sv then best_seed_val = sv end
        if sv < worst_seed_val then worst_seed_val = sv end
    end
    local saturation = (best_seed_val - worst_seed_val) / math.max(best_seed_val, 1)
    local eff_iters = max_iterations
    if V2.regimeAllocation and saturation < 0.05 then eff_iters = math.max(50, math.floor(max_iterations * 0.1)) end
    local main_seed = params.rngSeed or 2654435769
    local passes = 1
    local pass_seeds = { main_seed }
    local pass_chains = { to_chain(incumbent.placements) }
    if V2.multiSeedPolish then
        local all = {
            { name = "beam", s = beam_seed }, { name = "budgeted", s = bp_seed },
            { name = "ori", s = ori_seed }, { name = "greedy", s = greedy_seed },
        }
        if ori_seed2 ~= nil then all[#all + 1] = { name = "ori2", s = ori_seed2 } end
        table.sort(all, function(a, b)
            if a.s.totalValue ~= b.s.totalValue then return a.s.totalValue > b.s.totalValue end
            return a.name < b.name
        end)
        local inc_chain = pass_chains[1]
        local best_tv = incumbent.totalValue
        for si = 1, #all do
            if all[si].s ~= incumbent then
                local c2 = to_chain(all[si].s.placements)
                local frac = all[si].s.totalValue / math.max(best_tv, 1)
                if frac >= MULTI_SEED_MIN_QUAL_FRAC and seeds_distinct(inc_chain, c2) then
                    passes = 2
                    pass_seeds[2] = bxor(main_seed, MULTI_SEED_XOR_CONST)
                    pass_chains[2] = c2
                    break
                end
            end
        end
    end
    local iters_per_pass = math.max(1, math.floor(eff_iters / passes))
    local t0 = H.busy_clock(params)
    local time_budget_ms = params.timeBudgetMs or 30000
    local best_chain = snapshot(pass_chains[1])
    local best_score = score_of(pass_chains[1])
    for pass = 1, passes do
        rng = make_rng(pass_seeds[pass])
        chain = pass_chains[pass]
        cur_score = score_of(chain)
        local pass_best_chain = snapshot(chain)
        local pass_best_score = cur_score
        if V2.adaptiveWeights then reset_weights() end
        local temp = 0.05 * (cur_score > 1 and cur_score or 1)
        local temp0 = temp
        local stagnant = 0
        local last_update = 0
        local sa_base = bands.saLoop.base + bands.saLoop.span * ((pass - 1) / passes)
        local sa_span = bands.saLoop.span / passes
        for iter = 1, iters_per_pass do
            local trial, trial_score, op
            if V2.adaptiveWeights then
                op = select_op()
                trial, trial_score = OPS[op]()
                counts[op] += 1
            else
                local r = rng.next_int(100)
                if r < 40 then
                    trial, trial_score = op_shift()
                elseif r < 75 then
                    trial, trial_score = op_destroy_rebuild()
                elseif r < 88 then
                    trial, trial_score = op_remove_reinvest()
                elseif r < 96 then
                    trial, trial_score = op_insert_detour()
                elseif r < 99 or not V2.regionBeam then
                    trial, trial_score = op_two_opt()
                else
                    trial, trial_score = op_region_beam()
                end
            end
            if trial ~= nil and trial_score ~= nil then
                local d = trial_score - cur_score
                if d >= 0 or rng.next_float() < exp(d / (temp > 1e-06 and temp or 1e-06)) then
                    chain = trial
                    cur_score = trial_score
                    if pass_best_score < trial_score then
                        pass_best_chain = snapshot(trial)
                        pass_best_score = trial_score
                        stagnant = 0
                        if V2.adaptiveWeights and op ~= nil then scores[op] += SCORE_IMPROVED_BEST end
                    else
                        stagnant += 1
                        if V2.adaptiveWeights and op ~= nil then scores[op] += SCORE_ACCEPTED end
                    end
                else
                    stagnant += 1
                end
            else
                stagnant += 1
            end
            temp *= 0.9995
            if V2.periodicReheat then
                if stagnant >= REHEAT_STAGNANT then
                    chain = pass_best_chain
                    cur_score = pass_best_score
                    temp = temp0 * REHEAT_FRACTION
                    stagnant = 0
                elseif iter % REHEAT_PERIOD == 0 then
                    chain = pass_best_chain
                    cur_score = pass_best_score
                    temp = temp0 * REHEAT_FRACTION
                end
            end
            if V2.adaptiveWeights and iter - last_update >= ADAPTIVE_WEIGHT_PERIOD then
                update_weights()
                last_update = iter
            end
            H.maybe_yield(params, sa_base + sa_span * (iter / iters_per_pass))
            if band(iter, 255) == 0 and time_budget_ms < (H.busy_clock(params) - t0) * 1000 then break end
        end
        if best_score < pass_best_score then
            best_chain = pass_best_chain
            best_score = pass_best_score
        end
    end
    if not feasible(best_chain) then best_chain = to_chain(incumbent.placements) end
    local placements = {}
    local cov = zero_words()
    C.or_into(model, cov, placed_cov)
    local placed_n = pre_count
    for i = 1, #best_chain do
        local e = best_chain[i]
        local new_cov = zero_words()
        C.or_into(model, new_cov, cov)
        C.or_into(model, new_cov, e.words)
        local marginal = C.marginal(model, e.words, cov, placed_n)
        local ids = C.covered_ids(model, targets, cov, new_cov)
        placements[i] = { x = e.x, y = e.y, value = marginal, coveredTargetIds = ids }
        cov = new_cov
        placed_n += 1
    end
    local total
    if model.hasDynamicValues or model.wellRelay.hasWells then
        total = H.rescore(targets, pre_placed, placements, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, model.maxExplosives, params.wellRelay or model.wellRelay)
    else
        total = score_of(best_chain)
    end
    local result = { placements = placements, totalValue = total }
    if beam_seed.totalValue > result.totalValue then result = beam_seed end
    if bp_seed.totalValue > result.totalValue then result = bp_seed end
    if ori_seed.totalValue > result.totalValue then result = ori_seed end
    if greedy_seed.totalValue > result.totalValue then result = greedy_seed end
    return result
end

return solve
