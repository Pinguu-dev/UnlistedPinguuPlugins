local Grid = require("sort.grid")
local Slice = require("sort.slice")
local Packer = require("sort.packer")
local Recipe = require("sort.recipe")

local Blocks = {}

local MAX_SHAPES = 9
local WASTE = { 0.35, 1.1, 3 }

local function strip(items, cross, limit, columns)
    local used, pos, from, len = {}, {}, 0, 0
    for _, it in ipairs(items) do
        Slice.tick()
        local lu, lv = columns and it.w or it.h, columns and it.h or it.w
        if lv > cross then return nil end
        local found = false
        local u = from
        while not found do
            if u + lu > limit then return nil end
            for v = 0, cross - lv do
                local free = true
                for a = u, u + lu - 1 do
                    for b = v, v + lv - 1 do
                        if used[a * cross + b] then
                            free = false
                            break
                        end
                    end
                    if not free then break end
                end
                if free then
                    for a = u, u + lu - 1 do
                        for b = v, v + lv - 1 do used[a * cross + b] = true end
                    end
                    pos[it.id] = { u, v }
                    len = math.max(len, u + lu)
                    found = true
                    break
                end
            end
            u += 1
        end
        while true do
            local full = true
            for v = 0, cross - 1 do
                if not used[from * cross + v] then
                    full = false
                    break
                end
            end
            if not full then break end
            from += 1
        end
    end
    return { cross = cross, len = len, pos = pos }
end

local function shapes(group, size, columns)
    local out, best_len = {}, math.huge
    for cross = 1, size do
        local s = strip(group.items, cross, size, columns)
        if s and s.len < best_len then
            best_len = s.len
            s.waste = s.len * cross - group.cells
            out[#out + 1] = s
        end
        if best_len == 1 then break end
    end
    table.sort(out, function(a, b)
        if a.waste ~= b.waste then return a.waste < b.waste end
        return math.abs(a.len - a.cross) < math.abs(b.len - b.cross)
    end)
    for i = #out, MAX_SHAPES + 1, -1 do out[i] = nil end
    return out
end

local function sums(grid, size, columns)
    local out, row = {}, size + 1
    for v = 0, size do out[v] = 0 end
    for u = 1, size do
        out[u * row] = 0
        local line = 0
        for v = 1, size do
            if grid:get(columns and u - 1 or v - 1, columns and v - 1 or u - 1) ~= nil then line += 1 end
            out[u * row + v] = out[(u - 1) * row + v] + line
        end
    end
    return out, row
end

local function lay(base, size, list, columns, weight)
    local grid, placements = base:clone(), {}
    local spread = 0
    for _, g in ipairs(list) do
        local sum, row = sums(grid, size, columns)
        local best, best_u, best_v, best_cost = nil, 0, 0, math.huge
        for _, s in ipairs(g.shapes) do
            Slice.tick()
            local extra = s.waste * weight / size * 4 + s.len
            local found = false
            for u = 0, size - s.len do
                if u + extra >= best_cost then break end
                for v = 0, size - s.cross do
                    local a, b = u * row, (u + s.len) * row
                    if sum[b + v + s.cross] - sum[a + v + s.cross] - sum[b + v] + sum[a + v] == 0 then
                        best, best_u, best_v, best_cost, found = s, u, v, u + extra, true
                        break
                    end
                end
                if found then break end
            end
        end
        if not best then return nil end
        spread += math.abs(best.len - best.cross)
        for _, it in ipairs(g.items) do
            local q = best.pos[it.id]
            local x, y = best_u + q[1], best_v + q[2]
            if not columns then x, y = y, x end
            grid:place(it.id, x, y, it.w, it.h)
            placements[it.id] = { x = x, y = y }
        end
    end
    return placements, grid, spread
end

local function touching(owner, grid, x, y, w, h, group)
    local same, other = 0, 0
    local function look(cx, cy)
        local id = grid:get(cx, cy)
        if id == nil and cx >= 0 and cy >= 0 and cx < grid.width and cy < grid.height then return end
        if owner[id] == group and id ~= nil then same += 1 else other += 1 end
    end
    for i = x, x + w - 1 do
        look(i, y - 1)
        look(i, y + h)
    end
    for i = y, y + h - 1 do
        look(x - 1, i)
        look(x + w, i)
    end
    return same, other
end

local function flow(base, size, list, columns, by_size)
    local grid, placements, owner = base:clone(), {}, {}
    for gi, g in ipairs(list) do
        local items = g.items
        if by_size then
            items = table.clone(items)
            local rank = {}
            for i, it in ipairs(items) do rank[it.id] = i end
            table.sort(items, function(a, b)
                local sa, sb = a.w * a.h, b.w * b.h
                if sa ~= sb then return sa > sb end
                return rank[a.id] < rank[b.id]
            end)
        end
        for _, it in ipairs(items) do
            local bx, by, best = nil, nil, -math.huge
            for u = 0, size - 1 do
                Slice.tick()
                for v = 0, size - 1 do
                    local x, y = columns and u or v, columns and v or u
                    if x + it.w <= size and y + it.h <= size and grid:canPlace(x, y, it.w, it.h) then
                        local same, other = touching(owner, grid, x, y, it.w, it.h, gi)
                        local score = same * 60 + other * 6 - u * 14 - v
                        if score > best then bx, by, best = x, y, score end
                    end
                end
            end
            if not bx then return nil end
            grid:place(it.id, bx, by, it.w, it.h)
            owner[it.id] = gi
            placements[it.id] = { x = bx, y = by }
        end
    end
    return placements, grid
end

local function finish(base, items, raw, before, kind, list)
    local placements = Packer.stabilize(items, raw, function(it) return it.same end)
    local final, moved = base:clone(), 0
    for _, it in ipairs(items) do
        local pos = placements[it.id]
        if not final:place(it.id, pos.x, pos.y, it.w, it.h) then return nil end
        if pos.x ~= it.x or pos.y ~= it.y then moved += 1 end
    end
    return { ok = true, placements = placements, before = before, after = final:computeMetrics(), moved = moved, kind = kind, groups = list }
end

local function solve(base, size, list, columns)
    if #list == 0 then return {}, "blocks" end
    local whole = true
    for _, g in ipairs(list) do
        g.shapes = shapes(g, size, columns)
        whole = whole and #g.shapes > 0
    end
    if whole then
        local big = table.clone(list)
        table.sort(big, function(a, b)
            if a.cells ~= b.cells then return a.cells > b.cells end
            return a.key < b.key
        end)
        for _, order in ipairs({ list, big }) do
            local best, best_score = nil, -math.huge
            for _, weight in ipairs(WASTE) do
                local placements, grid, spread = lay(base, size, order, columns, weight)
                if placements then
                    local m = grid:computeMetrics()
                    local score = m.largestFreeRectArea * 10 - m.isolatedHoles * 6 - spread
                    if score > best_score then best, best_score = placements, score end
                end
            end
            if best then return best, "blocks" end
        end
    end
    for _, by_size in ipairs({ false, true }) do
        local placements = flow(base, size, list, columns, by_size)
        if placements then return placements, "flow" end
    end
    return nil
end

local function into_zone(grid, rect, it, columns)
    local lu, lv = columns and rect.w - it.w or rect.h - it.h, columns and rect.h - it.h or rect.w - it.w
    for u = 0, lu do
        for v = 0, lv do
            local x, y = rect.x + (columns and u or v), rect.y + (columns and v or u)
            if grid:canPlace(x, y, it.w, it.h) then
                grid:place(it.id, x, y, it.w, it.h)
                return { x = x, y = y }
            end
        end
    end
    return nil
end

local function with_zones(base, size, list, zones, columns)
    local grid, placed, rest, spill = base:clone(), {}, {}, 0
    for _, g in ipairs(list) do
        if g.rect then
            local left, cells = {}, 0
            for _, it in ipairs(g.items) do
                Slice.tick()
                local at = into_zone(grid, g.rect, it, columns)
                if at then
                    placed[it.id] = at
                else
                    left[#left + 1] = it
                    cells += it.w * it.h
                end
            end
            spill += #left
            if #left > 0 then rest[#rest + 1] = { key = g.key, items = left, cells = cells } end
        else
            rest[#rest + 1] = g
        end
    end
    local kept = grid:clone()
    for _, r in ipairs(zones) do
        for x = r.x, math.min(size, r.x + r.w) - 1 do
            for y = r.y, math.min(size, r.y + r.h) - 1 do
                if kept:get(x, y) == nil then kept:lockRect(x, y, 1, 1) end
            end
        end
    end
    local raw, kind = solve(kept, size, rest, columns)
    if not raw then raw, kind = solve(grid, size, rest, columns) end
    if not raw then
        local all = { items = {} }
        for _, g in ipairs(rest) do
            for _, it in ipairs(g.items) do all.items[#all.items + 1] = it end
        end
        raw, kind = flow(grid, size, { all }, columns, true), "tight"
    end
    if not raw then return nil end
    for id, at in pairs(placed) do raw[id] = at end
    return raw, kind, spill
end

function Blocks.pack(size, items, fixed, recipe, own, zones)
    local list, before_fn = Recipe.arrange(items, recipe, own)
    local columns = recipe.fill ~= "row_major"
    zones = zones or {}
    if #list > 1 or #zones > 0 then
        local base = Grid.new(size, size)
        for _, l in ipairs(fixed) do base:lockRect(l.x, l.y, l.w, l.h) end
        local now = base:clone()
        for _, it in ipairs(items) do
            if not now:place(it.id, it.x, it.y, it.w, it.h) then return { ok = false, message = "The tab changed while it was read. Try again." } end
        end
        local before = now:computeMetrics()
        local raw, kind, spill
        if #zones > 0 then
            raw, kind, spill = with_zones(base, size, list, zones, columns)
            if not raw then return { ok = false, message = "This tab is too full to keep these places free." } end
        else
            raw, kind = solve(base, size, list, columns)
        end
        local out = raw and finish(base, items, raw, before, kind, list)
        if out then
            out.spill = spill or 0
            return out
        end
    end
    local out = Packer.pack(size, size, items, fixed, {
        before = before_fn, same = function(it) return it.same end, weight = recipe.sort == "size" and 60 or 900, fillDirection = recipe.fill,
    })
    out.kind, out.groups, out.spill = #list > 1 and "tight" or "blocks", list, 0
    return out
end

return Blocks
