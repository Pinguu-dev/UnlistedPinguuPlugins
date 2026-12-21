local H = require("bot.expedition.helpers")
local C = require("bot.expedition.cells")
local Nav = require("bot.expedition.navgraph")

local sqrt = math.sqrt
local floor = math.floor
local ceil = math.ceil
local huge = math.huge
local rshift = bit32.rshift
local band = bit32.band
local bor = bit32.bor
local bnot = bit32.bnot
local lshift = bit32.lshift

local DEFAULT_BEAM_WIDTH = 2500
local DISCOUNT = 0.5
local MAGNET_W = 0.25
local REGION = 90
local USE_REACH_MASK = true
local HEAP_MULT = 2
local WORK_BUDGET = 52520017

local function copy_array(dst, src)
    for i = 1, #src do dst[i] = src[i] end
end

local function solve(params)
    if params.origin == nil or params.placementRange == nil or params.explosionRange == nil or params.explosivesLeft ~= nil and params.explosivesLeft <= 0 then
        return H.empty_plan()
    end
    local origin = params.origin
    local targets = params.targets or {}
    local T = #targets
    local relay = params.wellRelay or H.well_relay(targets)
    if T == 0 then return H.empty_plan() end
    local placement_range = params.placementRange
    local sep_sq = H.MIN_SEPARATION * H.MIN_SEPARATION
    local N = params.explosivesLeft or 1
    local base = params.progressBase or 0
    local span = params.progressSpan or 1
    local build_span = span * 0.15
    local nav_span = span * 0.15
    local beam_width = params.beamWidth or DEFAULT_BEAM_WIDTH
    if beam_width < 1 then beam_width = 1 end
    local bucket_cap = ceil(beam_width / 64)
    if bucket_cap < 1 then bucket_cap = 1 end
    local heap_cap = beam_width * HEAP_MULT
    local model = C.build(H.with_band(params, base, build_span))
    base += build_span
    span -= build_span
    local cells = model.cells
    local cell_count = model.cellCount
    local WORDS = model.wordCount
    local tx, ty, trsq = model.targetX, model.targetY, model.targetRangeSq
    local maxn = model.maxExplosives
    local dynamic = model.hasDynamicValues
    local buckets = model.hash.buckets
    local cell_size = model.hash.cellSize
    local function new_words()
        local w = {}
        for i = 1, WORDS do w[i] = 0 end
        return w
    end
    local function covered_ids(old_words, new_words_arr)
        return C.covered_ids(model, targets, old_words, new_words_arr)
    end
    local init_placed = {}
    local init_words = new_words()
    local init_value = 0
    if params.placed ~= nil then
        copy_array(init_placed, params.placed)
        for ti = 1, T do
            for pi = 1, #init_placed do
                local p = init_placed[pi]
                if H.dist_sq(p.x, p.y, tx[ti], ty[ti]) <= trsq[ti] then
                    local w = rshift(ti - 1, 5) + 1
                    local b = lshift(1, band(ti - 1, 31))
                    if band(init_words[w], b) == 0 then
                        init_words[w] = bor(init_words[w], b)
                        init_value += H.target_value(targets[ti], pi - 1, maxn)
                    end
                    break
                end
            end
        end
    end
    if relay.hasWells then
        for pi = 1, #init_placed do
            local p = init_placed[pi]
            local closure = {}
            H.collect_cell_closure(relay, p.x, p.y, tx, ty, trsq, closure)
            for ti in pairs(closure) do
                local w = rshift(ti - 1, 5) + 1
                local b = lshift(1, band(ti - 1, 31))
                if band(init_words[w], b) == 0 then
                    init_words[w] = bor(init_words[w], b)
                    init_value += H.target_value(targets[ti], pi - 1, maxn)
                end
            end
        end
    end
    local graph = Nav.build(H.with_band(params, base, nav_span), { origin })
    base += nav_span
    span -= nav_span
    local node_count = graph.nodeCount
    local node_index = graph.nodeIndex
    local nav_step = graph.navStep
    local max_k = N - 1
    local reach_value = {}
    for n = 1, node_count do
        local rv = {}
        for k = 0, max_k do rv[k] = 0 end
        reach_value[n] = rv
        if n % 128 == 0 then H.maybe_yield(params) end
    end
    local reach_mask
    if USE_REACH_MASK then
        reach_mask = {}
        for n = 1, node_count do
            local rm = {}
            for k = 0, max_k do
                local words = {}
                for w = 1, WORDS do words[w] = 0 end
                rm[k] = words
            end
            reach_mask[n] = rm
            if n % 64 == 0 then H.maybe_yield(params) end
        end
    end
    local magnet_all = {}
    for n = 1, node_count do magnet_all[n] = 0 end
    for ti = 1, T do
        local x0, y0 = tx[ti], ty[ti]
        local rsq = trsq[ti]
        local r = sqrt(rsq)
        local cx_lo = ceil((x0 - r) / nav_step) * nav_step
        local cx_hi = floor((x0 + r) / nav_step) * nav_step
        local cy_lo = ceil((y0 - r) / nav_step) * nav_step
        local cy_hi = floor((y0 + r) / nav_step) * nav_step
        local covering = {}
        local cc = 0
        for x = cx_lo, cx_hi, nav_step do
            local col = node_index[x]
            if col ~= nil then
                local dx = x - x0
                for y = cy_lo, cy_hi, nav_step do
                    local node = col[y]
                    if node ~= nil then
                        local dy = y - y0
                        if rsq >= dx * dx + dy * dy then
                            cc += 1
                            covering[cc] = node
                        end
                    end
                end
            end
        end
        if cc == 0 then
            local node = Nav.node_at(graph, x0, y0)
            if node ~= nil then
                cc = 1
                covering[1] = node
            end
        end
        if cc > 0 then
            local dist_t = Nav.bfs(graph, covering, params)
            local ref = H.reference_value(targets[ti], maxn)
            local is_rune = targets[ti].kind == "runeRemnant"
            local widx = rshift(ti - 1, 5) + 1
            local bitv = lshift(1, band(ti - 1, 31))
            for n = 1, node_count do
                local d = dist_t[n]
                if d ~= huge and d <= max_k then
                    local rv = reach_value[n]
                    for k = d, max_k do rv[k] += ref end
                    if reach_mask ~= nil then
                        local words = reach_mask[n][d]
                        words[widx] = bor(words[widx], bitv)
                    end
                    if is_rune then magnet_all[n] += ref / (d + 1) end
                end
                if n % 1024 == 0 then H.maybe_yield(params) end
            end
        end
        H.maybe_yield(params, base + span * (0.05 * ((ti - 1) / T)))
    end
    if reach_mask ~= nil then
        for n = 1, node_count do
            local rm = reach_mask[n]
            for k = 1, max_k do
                local prev, cur = rm[k - 1], rm[k]
                for w = 1, WORDS do cur[w] = bor(cur[w], prev[w]) end
            end
            if n % 512 == 0 then H.maybe_yield(params) end
        end
    end
    local cell_node, cell_magnet = {}, {}
    for ci = 1, cell_count do
        local cell = cells[ci]
        local node = Nav.node_at(graph, cell.cx, cell.cy)
        cell_node[ci] = node
        if node ~= nil then
            cell_magnet[ci] = MAGNET_W * magnet_all[node]
        else
            cell_magnet[ci] = 0
        end
        if ci % 256 == 0 then H.maybe_yield(params) end
    end
    local function worse(a, b)
        if a.score ~= b.score then return a.score < b.score end
        if a.ncv ~= b.ncv then return a.ncv < b.ncv end
        if a.cellValue ~= b.cellValue then return a.cellValue < b.cellValue end
        if a.cx ~= b.cx then return a.cx > b.cx end
        if a.cy ~= b.cy then return a.cy > b.cy end
        return a.bi > b.bi
    end
    local function sift_up(heap, i)
        while i > 1 do
            local parent = rshift(i, 1)
            if worse(heap[i], heap[parent]) then
                heap[i], heap[parent] = heap[parent], heap[i]
                i = parent
            else
                break
            end
        end
    end
    local function sift_down(heap, size)
        local i = 1
        while true do
            local l = i * 2
            if size < l then break end
            local smallest = l
            local r = l + 1
            if r <= size and worse(heap[r], heap[l]) then smallest = r end
            if worse(heap[smallest], heap[i]) then
                heap[i], heap[smallest] = heap[smallest], heap[i]
                i = smallest
            else
                break
            end
        end
    end
    local function build_beam(parent, c, nw)
        local new_placed = {}
        copy_array(new_placed, parent.placed)
        new_placed[#new_placed + 1] = { x = c.cx, y = c.cy }
        local new_placements = {}
        copy_array(new_placements, parent.placements)
        new_placements[#new_placements + 1] = { x = c.cx, y = c.cy, value = c.m, coveredTargetIds = covered_ids(parent.coveredWords, nw) }
        return { placed = new_placed, coveredWords = nw, coveredValue = c.ncv, placements = new_placements }
    end
    local beams = { { placed = init_placed, coveredWords = init_words, coveredValue = init_value, placements = {} } }
    local best_beam = beams[1]
    local work = 0
    local work_budget = params.beamPlusWorkBudget or WORK_BUDGET
    local step_scalar = {}
    local step_mask = USE_REACH_MASK and {} or nil
    for step = 1, N do
        local rem = N - step
        for ci = 1, cell_count do
            local node = cell_node[ci]
            if node ~= nil then
                step_scalar[ci] = reach_value[node][rem]
                if reach_mask ~= nil then step_mask[ci] = reach_mask[node][rem] end
            else
                step_scalar[ci] = 0
                if reach_mask ~= nil then step_mask[ci] = nil end
            end
        end
        local heap = {}
        local heap_size = 0
        local best_idx = 1
        for bi = 2, #beams do
            if beams[bi].coveredValue > beams[best_idx].coveredValue then best_idx = bi end
        end
        local greedy_pick
        local beams_count = #beams
        for bi = 1, #beams do
            local b = beams[bi]
            local placed_arr = b.placed
            local placed_count = #placed_arr
            local head = placed_arr[placed_count] or origin
            local rset = H.reach_of(params, head.x, head.y)
            local hx, hy = head.x, head.y
            local covered_words = b.coveredWords
            local covered_value = b.coveredValue
            local bx, by = floor(hx / cell_size), floor(hy / cell_size)
            for gx = bx - 1, bx + 1 do
                local col = buckets[gx]
                if col ~= nil then
                    for gy = by - 1, by + 1 do
                        local arr = col[gy]
                        if arr ~= nil then
                            for ai = 1, #arr do
                                local ci = arr[ai]
                                work += 1
                                local cell = cells[ci]
                                local cx, cy = cell.cx, cell.cy
                                if H.reachable(rset, cx, cy) then
                                    local cell_val = cell.value
                                    local scalar = step_scalar[ci]
                                    local magnet = cell_magnet[ci]
                                    local ahead = DISCOUNT * scalar + magnet
                                    if heap_size < heap_cap or covered_value + cell_val + ahead >= heap[1].score then
                                        local overlapping = false
                                        for pi = 1, placed_count do
                                            local p = placed_arr[pi]
                                            local pdx, pdy = cx - p.x, cy - p.y
                                            if sep_sq >= pdx * pdx + pdy * pdy then
                                                overlapping = true
                                                break
                                            end
                                        end
                                        if not overlapping then
                                            local m = C.marginal(model, cell.words, covered_words, placed_count)
                                            if m > 0 then
                                                local ncv = covered_value + m
                                                if heap_size < heap_cap or ncv + ahead >= heap[1].score then
                                                    local future
                                                    local sm = step_mask and step_mask[ci]
                                                    if sm ~= nil then
                                                        if dynamic then
                                                            future = C.marginal(model, sm, covered_words, placed_count + 1)
                                                        else
                                                            future = C.marginal_lut(model, sm, covered_words)
                                                        end
                                                    else
                                                        future = scalar
                                                    end
                                                    local score = ncv + DISCOUNT * future + magnet
                                                    if heap_size < heap_cap then
                                                        heap_size += 1
                                                        heap[heap_size] = { bi = bi, ci = ci, cx = cx, cy = cy, ncv = ncv, m = m, score = score, cellValue = cell_val }
                                                        sift_up(heap, heap_size)
                                                    else
                                                        local root = heap[1]
                                                        local root_worse
                                                        if root.score ~= score then
                                                            root_worse = score > root.score
                                                        elseif root.ncv ~= ncv then
                                                            root_worse = ncv > root.ncv
                                                        elseif root.cellValue ~= cell_val then
                                                            root_worse = cell_val > root.cellValue
                                                        elseif root.cx ~= cx then
                                                            root_worse = cx < root.cx
                                                        elseif root.cy ~= cy then
                                                            root_worse = cy < root.cy
                                                        else
                                                            root_worse = bi < root.bi
                                                        end
                                                        if root_worse then
                                                            root.bi, root.ci, root.cx, root.cy = bi, ci, cx, cy
                                                            root.ncv, root.m, root.score, root.cellValue = ncv, m, score, cell_val
                                                            sift_down(heap, heap_size)
                                                        end
                                                    end
                                                end
                                                if bi == best_idx then
                                                    local g = greedy_pick
                                                    local better
                                                    if g == nil then
                                                        better = true
                                                    elseif m ~= g.m then
                                                        better = m > g.m
                                                    elseif ncv ~= g.ncv then
                                                        better = ncv > g.ncv
                                                    elseif cell_val ~= g.cellValue then
                                                        better = cell_val > g.cellValue
                                                    elseif cx ~= g.cx then
                                                        better = cx < g.cx
                                                    elseif cy ~= g.cy then
                                                        better = cy < g.cy
                                                    else
                                                        better = bi < g.bi
                                                    end
                                                    if better then
                                                        if greedy_pick == nil then greedy_pick = {} end
                                                        g = greedy_pick
                                                        g.bi, g.ci, g.cx, g.cy = bi, ci, cx, cy
                                                        g.ncv, g.m, g.cellValue = ncv, m, cell_val
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                                if ai % 256 == 0 then H.maybe_yield(params) end
                            end
                        end
                    end
                end
            end
            H.maybe_yield(params, base + span * (0.05 + 0.95 * ((step - 1 + (bi - 1) / beams_count) / N)))
        end
        if heap_size == 0 then break end
        local selected = {}
        for i = 1, heap_size do selected[i] = heap[i] end
        H.sort(selected, function(a, b) return worse(b, a) end, params)
        local greedy_nw
        if greedy_pick ~= nil then
            local gpw = beams[greedy_pick.bi].coveredWords
            local gcw = cells[greedy_pick.ci].words
            greedy_nw = {}
            for w = 1, WORDS do greedy_nw[w] = bor(gpw[w], gcw[w]) end
        end
        local next_beams = {}
        local seen = {}
        local region_count = {}
        local function coverage_of(c)
            local nw = c.nw
            if nw == nil then
                local pw = beams[c.bi].coveredWords
                local cw = cells[c.ci].words
                nw = {}
                for w = 1, WORDS do nw[w] = bor(pw[w], cw[w]) end
                c.nw = nw
            end
            return nw
        end
        local function coverage_list(cx, cy)
            local col = seen[cx]
            if col == nil then
                col = {}
                seen[cx] = col
            end
            local list = col[cy]
            if list == nil then
                list = {}
                col[cy] = list
            end
            return list
        end
        local function is_duplicate(list, nw)
            for li = 1, #list do
                local s = list[li]
                local same = true
                for w = 1, WORDS do
                    if s[w] ~= nw[w] then
                        same = false
                        break
                    end
                end
                if same then return true end
            end
            return false
        end
        for i = 1, #selected do
            if beam_width <= #next_beams then break end
            local c = selected[i]
            local nw = coverage_of(c)
            local list = coverage_list(c.cx, c.cy)
            if is_duplicate(list, nw) then
                c.consumed = true
            else
                local rgx, rgy = floor(c.cx / REGION), floor(c.cy / REGION)
                local rcol = region_count[rgx]
                local rc = rcol ~= nil and rcol[rgy] or 0
                if rc < bucket_cap then
                    if rcol == nil then
                        rcol = {}
                        region_count[rgx] = rcol
                    end
                    rcol[rgy] = rc + 1
                    list[#list + 1] = nw
                    c.consumed = true
                    next_beams[#next_beams + 1] = build_beam(beams[c.bi], c, nw)
                end
            end
            if i % 256 == 0 then H.maybe_yield(params) end
        end
        if beam_width > #next_beams then
            for i = 1, #selected do
                if beam_width <= #next_beams then break end
                local c = selected[i]
                if not c.consumed then
                    local nw = coverage_of(c)
                    local list = coverage_list(c.cx, c.cy)
                    if is_duplicate(list, nw) then
                        c.consumed = true
                    else
                        list[#list + 1] = nw
                        next_beams[#next_beams + 1] = build_beam(beams[c.bi], c, nw)
                    end
                end
                if i % 256 == 0 then H.maybe_yield(params) end
            end
        end
        if greedy_pick ~= nil then
            local glist = coverage_list(greedy_pick.cx, greedy_pick.cy)
            if not is_duplicate(glist, greedy_nw) then
                next_beams[#next_beams + 1] = build_beam(beams[greedy_pick.bi], greedy_pick, greedy_nw)
            end
        end
        for i = 1, #next_beams do
            if next_beams[i].coveredValue > best_beam.coveredValue then best_beam = next_beams[i] end
        end
        beams = next_beams
        if work_budget <= work then break end
    end
    local placements = best_beam.placements
    local total = H.rescore(targets, params.placed, placements, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, maxn, params.wellRelay or model.wellRelay)
    return { placements = placements, totalValue = total }
end

return solve
