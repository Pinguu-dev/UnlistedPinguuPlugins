local H = require("bot.expedition.helpers")
local C = require("bot.expedition.cells")

local sqrt = math.sqrt
local floor = math.floor
local ceil = math.ceil
local rshift = bit32.rshift
local band = bit32.band
local bor = bit32.bor
local bnot = bit32.bnot
local lshift = bit32.lshift

local DEFAULT_BEAM_WIDTH = 1000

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
    if T == 0 then return H.empty_plan() end
    local placement_range = params.placementRange
    local explosion_range = params.explosionRange
    local sep_sq = H.MIN_SEPARATION * H.MIN_SEPARATION
    local overlap_sq = (explosion_range + placement_range) * (explosion_range + placement_range)
    local beam_width = params.beamWidth or DEFAULT_BEAM_WIDTH
    if beam_width < 1 then beam_width = 1 end
    local N = params.explosivesLeft or 1
    local pre_count = #(params.placed or {})
    local maxn = H.max_explosives(pre_count, params.explosivesLeft)
    local dynamic = H.any_dynamic(targets)
    local pctx = H.place_ctx(params)
    local base = params.progressBase or 0
    local span = params.progressSpan or 1
    local WORDS = floor((T - 1) / 32) + 1
    local relay = params.wellRelay or H.well_relay(targets)
    local tv, trsq, tx, ty = {}, {}, {}, {}
    for ti = 1, T do
        local t = targets[ti]
        tx[ti] = t.x
        ty[ti] = t.y
        if H.has_dynamic(t) then
            tv[ti] = H.target_value(t, pre_count, maxn)
        else
            tv[ti] = t.value or 0
        end
        local r = explosion_range + (t.size or 0)
        trsq[ti] = r * r
    end
    local function new_words()
        local w = {}
        for i = 1, WORDS do w[i] = 0 end
        return w
    end
    local function word_value(word, b)
        local sum = 0
        local p = 0
        while word ~= 0 do
            if band(word, 1) ~= 0 then sum += tv[b + p + 1] end
            word = rshift(word, 1)
            p += 1
        end
        return sum
    end
    local function marginal(cell_words, covered_words, placed_n)
        if dynamic then return H.marginal_from_words(targets, cell_words, covered_words, placed_n, maxn, WORDS) end
        local m = 0
        for w = 1, WORDS do
            local diff = band(cell_words[w], bnot(covered_words[w]))
            if diff ~= 0 then m += word_value(diff, (w - 1) * 32) end
        end
        return m
    end
    local function covered_ids(old_words, new_words_arr)
        local ids = {}
        for w = 1, WORDS do
            local diff = band(new_words_arr[w], bnot(old_words[w]))
            local b = (w - 1) * 32
            local p = 0
            while diff ~= 0 do
                if band(diff, 1) ~= 0 then
                    local t = targets[b + p + 1]
                    if t ~= nil and t.id ~= nil then ids[#ids + 1] = t.id end
                end
                diff = rshift(diff, 1)
                p += 1
            end
        end
        return ids
    end
    local step_size = 4
    local pos, seen_pos = {}, {}
    local function add(cx, cy)
        local col = seen_pos[cx]
        if col == nil then
            col = {}
            seen_pos[cx] = col
        end
        if col[cy] == nil then
            col[cy] = true
            pos[#pos + 1] = cx
            pos[#pos + 1] = cy
        end
    end
    for ti = 1, T do
        local t = targets[ti]
        local rsq = trsq[ti]
        local r = sqrt(rsq)
        local min_x = ceil((t.x - r) / step_size) * step_size
        local max_x = floor((t.x + r) / step_size) * step_size
        for cx = min_x, max_x, step_size do
            local dx = cx - t.x
            local s = rsq - dx * dx
            if s >= 0 then
                local dy = sqrt(s)
                local min_y = ceil((t.y - dy) / step_size) * step_size
                local max_y = floor((t.y + dy) / step_size) * step_size
                for cy = min_y, max_y, step_size do add(cx, cy) end
            end
        end
        add(floor(t.x + 0.5), floor(t.y + 0.5))
        H.maybe_yield(params, base + span * (1 / 60 * ((ti - 1) / T)))
    end
    for i = 1, T do
        local a = targets[i]
        local ra = sqrt(trsq[i])
        for j = i + 1, T do
            local b = targets[j]
            local rb = sqrt(trsq[j])
            local rmin = ra < rb and ra or rb
            if H.dist_sq(a.x, a.y, b.x, b.y) <= 4 * rmin * rmin then
                add(floor((a.x + b.x) / 2 + 0.5), floor((a.y + b.y) / 2 + 0.5))
            end
        end
        H.maybe_yield(params, base + span * (0.05 * (1 / 3 + (i - 1) / (T * 3))))
    end
    local fm = params.forbiddenModel
    local cells = {}
    for k = 1, #pos, 2 do
        local cx, cy = pos[k], pos[k + 1]
        if H.check_placeable(pctx, cx, cy) and (fm == nil or not fm.active or not fm.reject(cx, cy, relay, nil)) then
            local words
            local value = 0
            local reach
            if N > 1 then
                reach = {}
                for ki = 1, N - 1 do reach[ki] = 0 end
            end
            local closure
            if relay.hasWells then
                closure = {}
                H.collect_cell_closure(relay, cx, cy, tx, ty, trsq, closure)
            end
            for ti = 1, T do
                local t = targets[ti]
                local dsq = H.dist_sq(cx, cy, t.x, t.y)
                local rsq = trsq[ti]
                if dsq <= rsq or (closure ~= nil and closure[ti]) then
                    if words == nil then words = new_words() end
                    local w = rshift(ti - 1, 5) + 1
                    words[w] = bor(words[w], lshift(1, band(ti - 1, 31)))
                    value += tv[ti]
                elseif reach ~= nil then
                    local kmin = ceil((sqrt(dsq) - sqrt(rsq)) / placement_range)
                    if kmin <= N - 1 then
                        local ref = H.reference_value(t, maxn)
                        for ki = kmin, N - 1 do reach[ki] += ref end
                    end
                end
            end
            if words ~= nil then cells[#cells + 1] = { cx = cx, cy = cy, words = words, value = value, reach = reach } end
        end
        H.maybe_yield(params, base + span * (0.05 * (2 / 3 + (k - 1) / (#pos * 3))))
    end
    local list = {}
    for i = 1, #cells do
        list[i] = { x = cells[i].cx, y = cells[i].cy }
        if i % 1024 == 0 then H.maybe_yield(params) end
    end
    local bad = C.client_filter(params, list)
    if bad then
        local kept = {}
        for i = 1, #cells do
            if not bad[i] then kept[#kept + 1] = cells[i] end
        end
        cells = kept
    end
    local cell_count = #cells
    local init_placed = {}
    local init_words = new_words()
    local init_value = 0
    if params.placed ~= nil then
        copy_array(init_placed, params.placed)
        for ti = 1, T do
            local t = targets[ti]
            for pi = 1, #init_placed do
                local p = init_placed[pi]
                if H.dist_sq(p.x, p.y, t.x, t.y) <= trsq[ti] then
                    local w = rshift(ti - 1, 5) + 1
                    local b = lshift(1, band(ti - 1, 31))
                    if band(init_words[w], b) == 0 then
                        init_words[w] = bor(init_words[w], b)
                        init_value += H.target_value(t, pi - 1, maxn)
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
    local beams = { { placed = init_placed, coveredWords = init_words, coveredValue = init_value, placements = {} } }
    local best_beam = beams[1]
    local function worse(a, b)
        if a.ncv ~= b.ncv then return a.ncv < b.ncv end
        if a.bound ~= b.bound then return a.bound < b.bound end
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
    for step = 1, N do
        local remaining = N - step
        local heap = {}
        local heap_cap = beam_width * 4
        local heap_size = 0
        local best_idx = 1
        for bi = 2, #beams do
            if beams[bi].coveredValue > beams[best_idx].coveredValue then best_idx = bi end
        end
        local greedy_pick
        local beams_count = #beams
        local near_placed = {}
        for bi = 1, #beams do
            local b = beams[bi]
            local placed_arr = b.placed
            local placed_count = #placed_arr
            local head = placed_arr[placed_count] or origin
            local hx, hy = head.x, head.y
            local rset = H.reach_of(params, hx, hy)
            local covered_words = b.coveredWords
            local covered_value = b.coveredValue
            local near_count = 0
            for pi = 1, placed_count do
                local p = placed_arr[pi]
                local pdx, pdy = p.x - hx, p.y - hy
                if overlap_sq >= pdx * pdx + pdy * pdy then
                    near_count += 1
                    near_placed[near_count] = p
                end
            end
            for ci = 1, cell_count do
                local cell = cells[ci]
                local cx, cy = cell.cx, cell.cy
                if H.reachable(rset, cx, cy) and (heap_size < heap_cap or covered_value + cell.value >= heap[1].ncv) then
                    local overlapping = false
                    for pi = 1, near_count do
                        local p = near_placed[pi]
                        local pdx, pdy = cx - p.x, cy - p.y
                        if sep_sq >= pdx * pdx + pdy * pdy then
                            overlapping = true
                            break
                        end
                    end
                    if not overlapping then
                        local m = marginal(cell.words, covered_words, placed_count)
                        if m > 0 then
                            local ncv = covered_value + m
                            local bound = remaining > 0 and cell.reach[remaining] or 0
                            if heap_size < heap_cap then
                                heap_size += 1
                                heap[heap_size] = { bi = bi, ci = ci, cx = cx, cy = cy, ncv = ncv, m = m, bound = bound, cellValue = cell.value }
                                sift_up(heap, heap_size)
                            else
                                local root = heap[1]
                                local root_worse
                                if root.ncv ~= ncv then
                                    root_worse = ncv > root.ncv
                                elseif root.bound ~= bound then
                                    root_worse = bound > root.bound
                                elseif root.cellValue ~= cell.value then
                                    root_worse = root.cellValue < cell.value
                                elseif root.cx ~= cx then
                                    root_worse = cx < root.cx
                                elseif root.cy ~= cy then
                                    root_worse = cy < root.cy
                                else
                                    root_worse = bi < root.bi
                                end
                                if root_worse then
                                    root.bi, root.ci, root.cx, root.cy = bi, ci, cx, cy
                                    root.ncv, root.m, root.bound, root.cellValue = ncv, m, bound, cell.value
                                    sift_down(heap, heap_size)
                                end
                            end
                            local g = greedy_pick
                            if bi == best_idx and (g == nil or m > g.m or m == g.m and (ncv > g.ncv or g.ncv == ncv and (bound > g.bound or g.bound == bound and (g.cellValue < cell.value or g.cellValue == cell.value and (cx < g.cx or g.cx == cx and (cy < g.cy or g.cy == cy and bi < g.bi)))))) then
                                if greedy_pick == nil then greedy_pick = {} end
                                g = greedy_pick
                                g.bi, g.ci, g.cx, g.cy = bi, ci, cx, cy
                                g.ncv, g.m, g.bound, g.cellValue = ncv, m, bound, cell.value
                            end
                        end
                    end
                end
                if ci % 128 == 0 then H.maybe_yield(params) end
            end
            H.maybe_yield(params, base + span * (0.05 + 0.85 * ((step - 1 + (bi - 1) / beams_count) / N)))
        end
        if heap_size == 0 then break end
        local selected = {}
        for i = 1, heap_size do selected[i] = heap[i] end
        H.sort(selected, function(a, b) return worse(b, a) end, params)
        local next_beams = {}
        local seen = {}
        local greedy_kept = greedy_pick == nil
        local greedy_key
        if greedy_pick ~= nil then
            local gpw = beams[greedy_pick.bi].coveredWords
            local gcw = cells[greedy_pick.ci].words
            greedy_key = greedy_pick.cx .. "," .. greedy_pick.cy
            for w = 1, WORDS do greedy_key = greedy_key .. "," .. bor(gpw[w], gcw[w]) end
        end
        for i = 1, #selected do
            if beam_width <= #next_beams then break end
            local c = selected[i]
            local parent = beams[c.bi]
            local pw = parent.coveredWords
            local cw = cells[c.ci].words
            local nw = {}
            local key = c.cx .. "," .. c.cy
            for w = 1, WORDS do
                local v = bor(pw[w], cw[w])
                nw[w] = v
                key = key .. "," .. v
            end
            if not seen[key] then
                seen[key] = true
                next_beams[#next_beams + 1] = build_beam(parent, c, nw)
                if greedy_pick ~= nil and key == greedy_key then greedy_kept = true end
            end
            if i % 256 == 0 then H.maybe_yield(params) end
        end
        if not greedy_kept and greedy_pick ~= nil then
            local parent = beams[greedy_pick.bi]
            local cw = cells[greedy_pick.ci].words
            local pw = parent.coveredWords
            local nw = {}
            for w = 1, WORDS do nw[w] = bor(pw[w], cw[w]) end
            next_beams[#next_beams + 1] = build_beam(parent, greedy_pick, nw)
        end
        for i = 1, #next_beams do
            if next_beams[i].coveredValue > best_beam.coveredValue then best_beam = next_beams[i] end
        end
        beams = next_beams
    end
    local placements = best_beam.placements
    local total = H.rescore(targets, params.placed, placements, params.explosionBaseRange, params.explosionStatPercent, params.explosionAreaStatPercent, maxn, relay)
    return { placements = placements, totalValue = total }
end

return solve
