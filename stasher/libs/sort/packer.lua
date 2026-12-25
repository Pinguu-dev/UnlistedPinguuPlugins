local Grid = require("sort.grid")
local Slice = require("sort.slice")

local Packer = {}

local function itemClass(item)
    return item.className or "Unknown"
end

local function itemName(item)
    return item.name or ""
end

local function makeComparator(mode)
    return function(a, b)
        if mode == "compact" then
            local areaA, areaB = a.w * a.h, b.w * b.h
            if areaA ~= areaB then return areaA > areaB end
            if a.h ~= b.h then return a.h > b.h end
            if a.w ~= b.w then return a.w > b.w end
            local ca, cb = itemClass(a), itemClass(b)
            if ca ~= cb then return ca < cb end
            if (a.rarity or 0) ~= (b.rarity or 0) then return (a.rarity or 0) > (b.rarity or 0) end
        elseif mode == "category" then
            local ca, cb = itemClass(a), itemClass(b)
            if ca ~= cb then return ca < cb end
            if (a.rarity or 0) ~= (b.rarity or 0) then return (a.rarity or 0) > (b.rarity or 0) end
            local areaA, areaB = a.w * a.h, b.w * b.h
            if areaA ~= areaB then return areaA > areaB end
            if a.h ~= b.h then return a.h > b.h end
        elseif mode == "rarity" then
            if (a.rarity or 0) ~= (b.rarity or 0) then return (a.rarity or 0) > (b.rarity or 0) end
            local areaA, areaB = a.w * a.h, b.w * b.h
            if areaA ~= areaB then return areaA > areaB end
            local ca, cb = itemClass(a), itemClass(b)
            if ca ~= cb then return ca < cb end
            if a.h ~= b.h then return a.h > b.h end
        elseif mode == "ilvl" then
            if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) > (b.ilvl or 0) end
            if (a.rarity or 0) ~= (b.rarity or 0) then return (a.rarity or 0) > (b.rarity or 0) end
            local areaA, areaB = a.w * a.h, b.w * b.h
            if areaA ~= areaB then return areaA > areaB end
            local ca, cb = itemClass(a), itemClass(b)
            if ca ~= cb then return ca < cb end
        elseif mode == "name" then
            local na, nb = itemName(a), itemName(b)
            if na ~= nb then return na < nb end
            if (a.rarity or 0) ~= (b.rarity or 0) then return (a.rarity or 0) > (b.rarity or 0) end
            local areaA, areaB = a.w * a.h, b.w * b.h
            if areaA ~= areaB then return areaA > areaB end
        else
            local ca, cb = itemClass(a), itemClass(b)
            if ca ~= cb then return ca < cb end
            if (a.rarity or 0) ~= (b.rarity or 0) then return (a.rarity or 0) > (b.rarity or 0) end
            local areaA, areaB = a.w * a.h, b.w * b.h
            if areaA ~= areaB then return areaA > areaB end
            if a.h ~= b.h then return a.h > b.h end
            if a.w ~= b.w then return a.w > b.w end
        end

        local na, nb = itemName(a), itemName(b)
        if na ~= nb then return na < nb end
        return tostring(a.id) < tostring(b.id)
    end
end

local function equivalenceKey(mode, item)
    local sizeKey = tostring(item.w) .. "x" .. tostring(item.h)
    if mode == "compact" then
        return sizeKey
    elseif mode == "smart" then
        return sizeKey .. "|" .. itemClass(item)
    elseif mode == "category" then
        return sizeKey .. "|" .. itemClass(item) .. "|" .. tostring(item.rarity or 0)
    elseif mode == "rarity" then
        return sizeKey .. "|" .. tostring(item.rarity or 0)
    elseif mode == "ilvl" then
        return sizeKey .. "|" .. tostring(item.ilvl or 0) .. "|" .. tostring(item.rarity or 0)
    elseif mode == "name" then
        return sizeKey .. "|" .. itemName(item)
    end
    return sizeKey
end

local function sortedCopy(items, cmp)
    local copy = {}
    for i = 1, #items do
        copy[i] = items[i]
    end
    table.sort(copy, cmp)
    return copy
end

local function lineIsFull(grid, x, y, stepX, stepY, length)
    for i = 0, length - 1 do
        if grid:get(x + i * stepX, y + i * stepY) == nil then
            return false
        end
    end
    return true
end

local function packContactScan(grid, orderedItems, fillDirection)
    local placements = {}
    local width, height = grid.width, grid.height
    local isRowMajor = (fillDirection == "row_major")
    local xWeight = isRowMajor and 8 or 100
    local yWeight = isRowMajor and 100 or 8
    local minX, minY = 0, 0

    for i = 1, #orderedItems do
        Slice.tick()
        local item = orderedItems[i]
        local w, h = item.w, item.h
        if w > width or h > height then
            return false, nil
        end

        while minX < width and lineIsFull(grid, minX, 0, 0, 1, height) do
            minX = minX + 1
        end
        while minY < height and lineIsFull(grid, 0, minY, 1, 0, width) do
            minY = minY + 1
        end

        local bestX, bestY
        local bestScore = -math.huge
        local scoreCeiling = (w + h) * 12

        for x = minX, width - w do
            local columnCeiling = scoreCeiling - x * xWeight
            if columnCeiling - minY * yWeight <= bestScore then
                break
            end
            for y = minY, height - h do
                if columnCeiling - y * yWeight <= bestScore then
                    break
                end
                if grid:canPlace(x, y, w, h) then
                    local contact = grid:contactScore(x, y, w, h)
                    local gapPenalty = 0
                    if x > 0 and grid:get(x - 1, y) == nil and (x == 1 or grid:get(x - 2, y) ~= nil) then
                        gapPenalty = gapPenalty + 4
                    end
                    if y > 0 and grid:get(x, y - 1) == nil and (y == 1 or grid:get(x, y - 2) ~= nil) then
                        gapPenalty = gapPenalty + 4
                    end

                    local score = contact * 6 - x * xWeight - y * yWeight - gapPenalty
                    if score > bestScore then
                        bestScore = score
                        bestX, bestY = x, y
                    end
                end
            end
        end

        if bestX == nil then
            return false, nil
        end

        grid:place(item.id, bestX, bestY, w, h)
        placements[item.id] = { x = bestX, y = bestY }
    end

    return true, placements
end

local function computeMaximalFreeRects(grid)
    local width, height = grid.width, grid.height
    local rects = {}
    local heights = {}
    for x = 1, width do
        heights[x] = 0
    end

    local active = {}
    for y = 0, height - 1 do
        local rowRects = {}
        local stack = {}
        for x = 1, width + 1 do
            if x <= width then
                if grid:get(x - 1, y) == nil then
                    heights[x] = heights[x] + 1
                else
                    heights[x] = 0
                end
            end

            local hCur = (x <= width) and heights[x] or 0
            local startX = x - 1
            while #stack > 0 and stack[#stack].h > hCur do
                local top = stack[#stack]
                stack[#stack] = nil
                startX = top.x
                local rw = (x - 1) - top.x
                if rw > 0 and top.h > 0 then
                    rowRects[#rowRects + 1] = {
                        x = top.x,
                        y = y - top.h + 1,
                        w = rw,
                        h = top.h,
                    }
                end
            end

            if hCur > 0 and (#stack == 0 or stack[#stack].h < hCur) then
                stack[#stack + 1] = { x = startX, h = hCur }
            end
        end
        for i = 1, #rowRects do
            local r = rowRects[i]
            local extendsDown = false
            if y + 1 < height then
                extendsDown = true
                for dx = 0, r.w - 1 do
                    if grid:get(r.x + dx, y + 1) ~= nil then
                        extendsDown = false
                        break
                    end
                end
            end
            if not extendsDown then
                active[#active + 1] = r
            end
        end
    end
    for i = 1, #active do
        local a = active[i]
        local contained = false
        for j = 1, #active do
            if i ~= j then
                local b = active[j]
                if a.x >= b.x and a.y >= b.y and (a.x + a.w) <= (b.x + b.w) and (a.y + a.h) <= (b.y + b.h) then
                    contained = true
                    break
                end
            end
        end
        if not contained then
            rects[#rects + 1] = a
        end
    end

    return rects
end

local function packMaxRects(grid, orderedItems, heuristic, fillDirection)
    local freeRects = computeMaximalFreeRects(grid)
    local placements = {}
    local isRowMajor = (fillDirection == "row_major")

    for i = 1, #orderedItems do
        Slice.tick()
        local item = orderedItems[i]
        local w, h = item.w, item.h
        local bestX, bestY
        local bestPrimary = math.huge
        local bestSecondary = math.huge
        local bestContact = -1

        for rIdx = 1, #freeRects do
            local r = freeRects[rIdx]
            if r.w >= w and r.h >= h then
                local x, y = r.x, r.y
                local leftoverH = r.w - w
                local leftoverV = r.h - h
                local shortSide = math.min(leftoverH, leftoverV)
                local areaFit = r.w * r.h - w * h
                local contact = grid:contactScore(x, y, w, h)
                local fillCoord = isRowMajor and (y * 100 + x) or (x * 100 + y)

                local pMetric, sMetric
                if heuristic == "bssf" then
                    pMetric = fillCoord * 4 + shortSide * 25
                    sMetric = areaFit
                else
                    pMetric = fillCoord * 4 + areaFit * 8
                    sMetric = shortSide
                end

                if pMetric < bestPrimary
                    or (pMetric == bestPrimary and (sMetric < bestSecondary or (sMetric == bestSecondary and contact > bestContact)))
                then
                    bestPrimary = pMetric
                    bestSecondary = sMetric
                    bestContact = contact
                    bestX, bestY = x, y
                end
            end
        end

        if bestX == nil then
            return false, nil
        end

        grid:place(item.id, bestX, bestY, w, h)
        placements[item.id] = { x = bestX, y = bestY }
        local nextRects = {}
        local px1, py1, px2, py2 = bestX, bestY, bestX + w, bestY + h
        for rIdx = 1, #freeRects do
            local r = freeRects[rIdx]
            local rx1, ry1, rx2, ry2 = r.x, r.y, r.x + r.w, r.y + r.h
            if px1 >= rx2 or px2 <= rx1 or py1 >= ry2 or py2 <= ry1 then
                nextRects[#nextRects + 1] = r
            else
                if px1 > rx1 then
                    nextRects[#nextRects + 1] = { x = rx1, y = ry1, w = px1 - rx1, h = r.h }
                end
                if px2 < rx2 then
                    nextRects[#nextRects + 1] = { x = px2, y = ry1, w = rx2 - px2, h = r.h }
                end
                if py1 > ry1 then
                    nextRects[#nextRects + 1] = { x = rx1, y = ry1, w = r.w, h = py1 - ry1 }
                end
                if py2 < ry2 then
                    nextRects[#nextRects + 1] = { x = rx1, y = py2, w = r.w, h = ry2 - py2 }
                end
            end
        end
        local pruned = {}
        for aIdx = 1, #nextRects do
            Slice.tick()
            local a = nextRects[aIdx]
            local contained = false
            for bIdx = 1, #nextRects do
                if aIdx ~= bIdx then
                    local b = nextRects[bIdx]
                    if a.x >= b.x and a.y >= b.y and (a.x + a.w) <= (b.x + b.w) and (a.y + a.h) <= (b.y + b.h) then
                        if not (a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h and aIdx < bIdx) then
                            contained = true
                            break
                        end
                    end
                end
            end
            if not contained then
                pruned[#pruned + 1] = a
            end
        end
        freeRects = pruned
    end

    return true, placements
end

local function orderForStripAlignment(items, cmp, fillDirection)
    local base = sortedCopy(items, cmp)
    local tiers = {}

    if fillDirection == "row_major" then
        for i = 1, #base do
            local item = base[i]
            local key = item.h
            tiers[key] = tiers[key] or {}
            tiers[key][#tiers[key] + 1] = item
        end
        local keys = {}
        for k in pairs(tiers) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return a > b end)

        local out = {}
        for _, k in ipairs(keys) do
            for _, item in ipairs(tiers[k]) do
                out[#out + 1] = item
            end
        end
        return out
    end
    local wide, narrow = {}, {}
    for i = 1, #base do
        local item = base[i]
        if item.w >= 2 then
            wide[#wide + 1] = item
        else
            narrow[#narrow + 1] = item
        end
    end

    local out = {}
    for i = 1, #wide do out[#out + 1] = wide[i] end
    for i = 1, #narrow do out[#out + 1] = narrow[i] end
    return out
end

local function stabilizePlacements(items, rawPlacements, sortMode)
    local byClass = {}
    for i = 1, #items do
        local item = items[i]
        local key = equivalenceKey(sortMode, item)
        local group = byClass[key]
        if group == nil then
            group = { items = {}, slots = {} }
            byClass[key] = group
        end
        group.items[#group.items + 1] = item
        local pos = rawPlacements[item.id]
        group.slots[#group.slots + 1] = { x = pos.x, y = pos.y }
    end

    local finalPlacements = {}
    for _, group in pairs(byClass) do
        local gItems = group.items
        local gSlots = group.slots
        local itemAssigned = {}
        local slotUsed = {}
        for i = 1, #gItems do
            local item = gItems[i]
            for s = 1, #gSlots do
                if not slotUsed[s] and item.x == gSlots[s].x and item.y == gSlots[s].y then
                    finalPlacements[item.id] = { x = gSlots[s].x, y = gSlots[s].y }
                    itemAssigned[i] = true
                    slotUsed[s] = true
                    break
                end
            end
        end
        for i = 1, #gItems do
            Slice.tick()
            if not itemAssigned[i] then
                local item = gItems[i]
                local bestSlotIdx
                local bestDist = math.huge
                for s = 1, #gSlots do
                    if not slotUsed[s] then
                        local dist = math.abs(item.x - gSlots[s].x) + math.abs(item.y - gSlots[s].y)
                        if dist < bestDist then
                            bestDist = dist
                            bestSlotIdx = s
                        end
                    end
                end
                slotUsed[bestSlotIdx] = true
                finalPlacements[item.id] = { x = gSlots[bestSlotIdx].x, y = gSlots[bestSlotIdx].y }
            end
        end
    end

    return finalPlacements
end

local function computeSortInversionRatio(items, placements, cmp, fillDirection)
    local n = #items
    if n < 2 then
        return 0
    end

    local ordered = sortedCopy(items, cmp)
    local rank = {}
    for i = 1, n do
        rank[ordered[i].id] = i
    end

    local byPos = {}
    for i = 1, n do
        byPos[i] = items[i]
    end

    local isRowMajor = (fillDirection == "row_major")
    table.sort(byPos, function(a, b)
        local pa, pb = placements[a.id], placements[b.id]
        if isRowMajor then
            if pa.y ~= pb.y then return pa.y < pb.y end
            return pa.x < pb.x
        else
            if pa.x ~= pb.x then return pa.x < pb.x end
            return pa.y < pb.y
        end
    end)

    local inversions = 0
    local totalPairs = n * (n - 1) / 2
    for i = 1, n - 1 do
        Slice.tick()
        local ri = rank[byPos[i].id]
        for j = i + 1, n do
            if ri > rank[byPos[j].id] then
                inversions = inversions + 1
            end
        end
    end

    return inversions / totalPairs
end

local function countMovedItems(items, placements)
    local moved = 0
    for i = 1, #items do
        local item = items[i]
        local p = placements[item.id]
        if p.x ~= item.x or p.y ~= item.y then
            moved = moved + 1
        end
    end
    return moved
end

local function scoreLayout(grid, items, placements, cmp, sortMode, fillDirection)
    local metrics = grid:computeMetrics()
    local movedCount = countMovedItems(items, placements)
    local invRatio = computeSortInversionRatio(items, placements, cmp, fillDirection)

    local sortWeight = 0
    if sortMode == "category" or sortMode == "rarity" or sortMode == "ilvl" or sortMode == "name" then
        sortWeight = 600
    elseif sortMode == "smart" then
        sortWeight = 220
    end

    local trailingBonus = (fillDirection == "row_major")
        and (metrics.emptyTrailingRows * 55 + metrics.emptyTrailingCols * 20)
        or (metrics.emptyTrailingCols * 55 + metrics.emptyTrailingRows * 20)

    local score = metrics.largestFreeRectArea * 100
        + trailingBonus
        - metrics.isolatedHoles * 220
        - math.max(0, metrics.emptyComponents - 1) * 90
        - (metrics.boundingW * metrics.boundingH) * 2
        - invRatio * sortWeight
        - movedCount * 1.25

    return score, metrics, movedCount
end
local RESCUE_KEYS = {
    function(i) return i.h, i.w end,
    function(i) return i.w, i.h end,
    function(i) return math.max(i.w, i.h), i.w * i.h end,
    function(i) return i.w + i.h, i.w * i.h end,
}

function Packer.pack(width, height, items, locked, options)
    local sortMode = options.sortMode
    local fillDirection = options.fillDirection
    local cmp = makeComparator(sortMode)

    local base = Grid.new(width, height)
    for _, l in ipairs(locked) do base:lockRect(l.x, l.y, l.w, l.h) end

    local current = base:clone()
    local currentPlacements = {}
    for _, item in ipairs(items) do
        if not current:place(item.id, item.x, item.y, item.w, item.h) then
            return { ok = false, message = "The tab changed while it was read. Try again." }
        end
        currentPlacements[item.id] = { x = item.x, y = item.y }
    end
    local currentScore, before = scoreLayout(current, items, currentPlacements, cmp, sortMode, fillDirection)
    local unchanged = { ok = true, placements = currentPlacements, before = before, after = before, moved = 0 }
    if #items == 0 then return unchanged end

    local best = nil
    local function try(pack, arg, order)
        local grid = base:clone()
        local ok, raw
        if arg then
            ok, raw = pack(grid, order, arg, fillDirection)
        else
            ok, raw = pack(grid, order, fillDirection)
        end
        if not ok then return end
        local placements = stabilizePlacements(items, raw, sortMode)
        local final = base:clone()
        for _, item in ipairs(items) do
            local pos = placements[item.id]
            if not final:place(item.id, pos.x, pos.y, item.w, item.h) then return end
        end
        local score, metrics, moved = scoreLayout(final, items, placements, cmp, sortMode, fillDirection)
        if not best or score > best.score then
            best = { score = score, after = metrics, moved = moved, placements = placements }
        end
    end

    local byUser = sortedCopy(items, cmp)
    local byStrip = orderForStripAlignment(items, cmp, fillDirection)
    local byArea = sortedCopy(items, makeComparator("compact"))
    try(packMaxRects, "bssf", byUser)
    try(packMaxRects, "baf", byUser)
    try(packContactScan, nil, byUser)
    try(packMaxRects, "bssf", byStrip)
    try(packContactScan, nil, byStrip)
    try(packMaxRects, "bssf", byArea)
    try(packMaxRects, "baf", byArea)

    if not best then
        for _, key in ipairs(RESCUE_KEYS) do
            local order = sortedCopy(items, function(a, b)
                local a1, a2 = key(a)
                local b1, b2 = key(b)
                if a1 ~= b1 then return a1 > b1 end
                if a2 ~= b2 then return a2 > b2 end
                return cmp(a, b)
            end)
            try(packMaxRects, "bssf", order)
            try(packMaxRects, "baf", order)
            try(packContactScan, nil, order)
            if best then break end
        end
    end

    if not best then return unchanged end
    if best.moved == 0 or (currentScore >= best.score - 0.5 and before.isolatedHoles <= best.after.isolatedHoles) then
        return unchanged
    end
    return { ok = true, placements = best.placements, before = before, after = best.after, moved = best.moved }
end

return Packer
