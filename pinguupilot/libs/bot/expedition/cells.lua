local H = require("bot.expedition.helpers")

local sqrt = math.sqrt
local floor = math.floor
local ceil = math.ceil
local rshift = bit32.rshift
local band = bit32.band
local bor = bit32.bor
local bnot = bit32.bnot
local lshift = bit32.lshift

local C = {}

local function word_value(target_value, word, base)
    local sum = 0
    local p = 0
    while word ~= 0 do
        if band(word, 1) ~= 0 then sum += target_value[base + p + 1] end
        word = rshift(word, 1)
        p += 1
    end
    return sum
end

function C.new_words(model)
    local w = {}
    for i = 1, model.wordCount do w[i] = 0 end
    return w
end

function C.or_into(model, dst, src)
    for w = 1, model.wordCount do dst[w] = bor(dst[w], src[w]) end
end

function C.marginal(model, cell_words, covered_words, placed_n)
    if model.hasDynamicValues then
        return H.marginal_from_words(model.targets, cell_words, covered_words, placed_n or 0, model.maxExplosives, model.wordCount)
    end
    local tv = model.targetValue
    local m = 0
    for w = 1, model.wordCount do
        local diff = band(cell_words[w], bnot(covered_words[w]))
        if diff ~= 0 then m += word_value(tv, diff, (w - 1) * 32) end
    end
    return m
end

function C.marginal_lut(model, cell_words, covered_words)
    local lut = model.lut
    local m = 0
    for w = 1, model.wordCount do
        local diff = band(cell_words[w], bnot(covered_words[w]))
        if diff ~= 0 then
            local lw = lut[w]
            m += lw[1][band(diff, 255)] + lw[2][band(rshift(diff, 8), 255)] + lw[3][band(rshift(diff, 16), 255)] + lw[4][band(rshift(diff, 24), 255)]
        end
    end
    return m
end

function C.total(model, covered_words)
    if model.hasDynamicValues then error("cells.total is invalid with dynamic values") end
    local tv = model.targetValue
    local sum = 0
    for w = 1, model.wordCount do
        local word = covered_words[w]
        if word ~= 0 then sum += word_value(tv, word, (w - 1) * 32) end
    end
    return sum
end

local function or_closure(model, words, value, cx, cy)
    local relay = model.wellRelay
    if relay == nil or not relay.hasWells then return words, value end
    local set = {}
    H.collect_cell_closure(relay, cx, cy, model.targetX, model.targetY, model.targetRangeSq, set)
    for ti in pairs(set) do
        if words == nil then words = C.new_words(model) end
        local w = rshift(ti - 1, 5) + 1
        local b = lshift(1, band(ti - 1, 31))
        if band(words[w], b) == 0 then
            words[w] = bor(words[w], b)
            value += model.targetValue[ti]
        end
    end
    return words, value
end

function C.compute_words(model, cx, cy, placed_n)
    local tx, ty, trsq, tv = model.targetX, model.targetY, model.targetRangeSq, model.targetValue
    local words
    local value = 0
    local placed = placed_n or 0
    for ti = 1, model.trackedT do
        if H.dist_sq(cx, cy, tx[ti], ty[ti]) <= trsq[ti] then
            if words == nil then words = C.new_words(model) end
            local w = rshift(ti - 1, 5) + 1
            words[w] = bor(words[w], lshift(1, band(ti - 1, 31)))
            if model.hasDynamicValues then
                value += H.target_value(model.targets[ti], placed, model.maxExplosives)
            else
                value += tv[ti]
            end
        end
    end
    return or_closure(model, words, value, cx, cy)
end

function C.covered_ids(model, targets, old_words, new_words)
    local ids = {}
    for w = 1, model.wordCount do
        local diff = band(new_words[w], bnot(old_words[w]))
        local base = (w - 1) * 32
        local p = 0
        while diff ~= 0 do
            if band(diff, 1) ~= 0 then
                local t = targets[base + p + 1]
                if t ~= nil and t.id ~= nil then ids[#ids + 1] = t.id end
            end
            diff = rshift(diff, 1)
            p += 1
        end
    end
    return ids
end

function C.query_near(model, x, y)
    local hash = model.hash
    local size = hash.cellSize
    local buckets = hash.buckets
    local bx, by = floor(x / size), floor(y / size)
    local result = {}
    local n = 0
    for gx = bx - 1, bx + 1 do
        local col = buckets[gx]
        if col ~= nil then
            for gy = by - 1, by + 1 do
                local arr = col[gy]
                if arr ~= nil then
                    for k = 1, #arr do
                        n += 1
                        result[n] = arr[k]
                    end
                end
            end
        end
    end
    table.sort(result)
    return result
end

function C.client_filter(params, list)
    local check = params.checkCells
    if not check or #list == 0 then return nil end
    local cache = params.clientCache
    if cache == nil then
        cache = {}
        params.clientCache = cache
    end
    if cache.off then return nil end
    local origin = params.origin
    local from = { x = floor(origin.x + 0.5), y = floor(origin.y + 0.5) }
    local todo = {}
    for i = 1, #list do
        local key = list[i].x * 100000 + list[i].y
        if cache[key] == nil then
            cache[key] = false
            todo[#todo + 1] = list[i]
        end
    end
    local i = 1
    while i <= #todo do
        local batch = {}
        for k = i, math.min(#todo, i + H.CHECK_BATCH - 1) do batch[#batch + 1] = { x = todo[k].x, y = todo[k].y } end
        local verdicts = check(batch, from, params.placed or {})
        if type(verdicts) ~= "table" then
            cache.off = true
            return nil
        end
        for k, v in ipairs(verdicts) do
            if type(v) == "table" and v.ok ~= true then
                local r = v.reason
                if r == "head_outside" or r == "no_grid" then
                    cache.off = true
                    return nil
                end
                if r == "spacing" or r == "no_placement" or r == "outside_grid" or r == "no_route" then
                    cache[batch[k].x * 100000 + batch[k].y] = true
                end
            end
        end
        i += H.CHECK_BATCH
        H.maybe_yield(params)
    end
    local bad = {}
    for k = 1, #list do
        if cache[list[k].x * 100000 + list[k].y] then bad[k] = true end
    end
    return bad
end

function C.build(params)
    local targets = params.targets or {}
    local T = #targets
    local explosion_range = params.explosionRange
    local placement_range = params.placementRange
    local base = params.progressBase or 0
    local span = params.progressSpan or 1
    local pctx = H.place_ctx(params)
    local word_count = floor((T - 1) / 32) + 1
    local step = 4
    local placed_count = #(params.placed or {})
    local maxn = H.max_explosives(placed_count, params.explosivesLeft)
    local dynamic = H.any_dynamic(targets)
    local relay = params.wellRelay or H.well_relay(targets)
    local tv, trsq, tx, ty = {}, {}, {}, {}
    for ti = 1, T do
        local t = targets[ti]
        if H.has_dynamic(t) then
            tv[ti] = H.target_value(t, placed_count, maxn)
        else
            tv[ti] = t.value or 0
        end
        local r = explosion_range + (t.size or 0)
        trsq[ti] = r * r
        tx[ti] = t.x
        ty[ti] = t.y
    end
    local model = {
        targetValue = tv, targetRangeSq = trsq, targetX = tx, targetY = ty, hasDynamicValues = dynamic,
        wellRelay = relay, wordCount = word_count, maxExplosives = maxn, trackedT = T, targets = targets,
    }
    local lut
    if not dynamic then
        lut = {}
        for w = 1, word_count do
            local wbase = (w - 1) * 32
            local lw = {}
            for bp = 1, 4 do
                local bbase = wbase + (bp - 1) * 8
                local entry = {}
                for bv = 0, 255 do
                    local sum = 0
                    for k = 0, 7 do
                        if band(bv, lshift(1, k)) ~= 0 then
                            local ti = bbase + k + 1
                            if ti <= T then sum += tv[ti] end
                        end
                    end
                    entry[bv] = sum
                end
                lw[bp] = entry
            end
            lut[w] = lw
        end
    end
    local pos, seen = {}, {}
    local function add(cx, cy)
        local col = seen[cx]
        if col == nil then
            col = {}
            seen[cx] = col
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
        local min_x = ceil((t.x - r) / step) * step
        local max_x = floor((t.x + r) / step) * step
        for cx = min_x, max_x, step do
            local dx = cx - t.x
            local s = rsq - dx * dx
            if s >= 0 then
                local dy = sqrt(s)
                local min_y = ceil((t.y - dy) / step) * step
                local max_y = floor((t.y + dy) / step) * step
                for cy = min_y, max_y, step do add(cx, cy) end
            end
        end
        add(floor(t.x + 0.5), floor(t.y + 0.5))
        H.maybe_yield(params, base + span * ((ti - 1) / (T * 3)))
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
        H.maybe_yield(params, base + span * (1 / 3 + (i - 1) / (T * 3)))
    end
    local fm = params.forbiddenModel
    local cells = {}
    for k = 1, #pos, 2 do
        local cx, cy = pos[k], pos[k + 1]
        if H.check_placeable(pctx, cx, cy) and (fm == nil or not fm.active or not fm.reject(cx, cy, relay, nil)) then
            local words
            local value = 0
            for ti = 1, T do
                if H.dist_sq(cx, cy, tx[ti], ty[ti]) <= trsq[ti] then
                    if words == nil then
                        words = {}
                        for wi = 1, word_count do words[wi] = 0 end
                    end
                    local w = rshift(ti - 1, 5) + 1
                    words[w] = bor(words[w], lshift(1, band(ti - 1, 31)))
                    value += tv[ti]
                end
            end
            words, value = or_closure(model, words, value, cx, cy)
            if words ~= nil then cells[#cells + 1] = { cx = cx, cy = cy, words = words, value = value } end
        end
        H.maybe_yield(params, base + span * (2 / 3 + (k - 1) / (#pos * 3)))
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
    local count = #cells
    local size = ceil(placement_range)
    local buckets = {}
    for i = 1, count do
        local c = cells[i]
        local bx, by = floor(c.cx / size), floor(c.cy / size)
        local col = buckets[bx]
        if col == nil then
            col = {}
            buckets[bx] = col
        end
        local arr = col[by]
        if arr == nil then
            arr = {}
            col[by] = arr
        end
        arr[#arr + 1] = i
        if i % 1024 == 0 then H.maybe_yield(params) end
    end
    model.cells = cells
    model.cellCount = count
    model.hash = { cellSize = size, buckets = buckets }
    model.lut = lut
    return model
end

return C
