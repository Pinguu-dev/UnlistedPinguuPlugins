local Grid = {}
Grid.__index = Grid

Grid.LOCKED = "__LOCKED__"

function Grid.new(width, height)
    assert(type(width) == "number" and width > 0, "Grid width must be positive")
    assert(type(height) == "number" and height > 0, "Grid height must be positive")

    local self = setmetatable({
        width = width,
        height = height,
        cells = {},
    }, Grid)

    return self
end

function Grid:clone()
    local copy = Grid.new(self.width, self.height)
    local src = self.cells
    local dst = copy.cells
    local total = self.width * self.height
    for i = 1, total do
        if src[i] ~= nil then
            dst[i] = src[i]
        end
    end
    return copy
end

function Grid:inBounds(x, y, w, h)
    local iw = w or 1
    local ih = h or 1
    return x >= 0 and y >= 0 and iw >= 1 and ih >= 1 and (x + iw) <= self.width and (y + ih) <= self.height
end

function Grid:get(x, y)
    if x < 0 or y < 0 or x >= self.width or y >= self.height then
        return Grid.LOCKED
    end
    return self.cells[y * self.width + x + 1]
end

function Grid:canPlace(x, y, w, h, ignoreId)
    if not self:inBounds(x, y, w, h) then
        return false
    end

    local cells = self.cells
    local width = self.width
    for dy = 0, h - 1 do
        local rowBase = (y + dy) * width + x + 1
        for dx = 0, w - 1 do
            local val = cells[rowBase + dx]
            if val ~= nil and val ~= ignoreId then
                return false
            end
        end
    end

    return true
end

function Grid:place(id, x, y, w, h)
    assert(id ~= nil, "Grid:place requires a non-nil id")
    if not self:canPlace(x, y, w, h, id) then
        return false
    end

    local cells = self.cells
    local width = self.width
    for dy = 0, h - 1 do
        local rowBase = (y + dy) * width + x + 1
        for dx = 0, w - 1 do
            cells[rowBase + dx] = id
        end
    end

    return true
end

function Grid:lockRect(x, y, w, h)
    local x0 = math.max(0, x)
    local y0 = math.max(0, y)
    local x1 = math.min(self.width - 1, x + w - 1)
    local y1 = math.min(self.height - 1, y + h - 1)

    local cells = self.cells
    local width = self.width
    for cy = y0, y1 do
        local rowBase = cy * width + 1
        for cx = x0, x1 do
            cells[rowBase + cx] = Grid.LOCKED
        end
    end
end

function Grid:remove(id, x, y, w, h)
    local cells = self.cells
    local width = self.width
    if x ~= nil and y ~= nil and w ~= nil and h ~= nil then
        local x0 = math.max(0, x)
        local y0 = math.max(0, y)
        local x1 = math.min(width - 1, x + w - 1)
        local y1 = math.min(self.height - 1, y + h - 1)
        for cy = y0, y1 do
            local rowBase = cy * width + 1
            for cx = x0, x1 do
                if cells[rowBase + cx] == id then
                    cells[rowBase + cx] = nil
                end
            end
        end
        return
    end

    local total = width * self.height
    for i = 1, total do
        if cells[i] == id then
            cells[i] = nil
        end
    end
end

function Grid:getOverlapping(x, y, w, h, ignoreId)
    if not self:inBounds(x, y, w, h) then
        return {}, true
    end

    local cells = self.cells
    local width = self.width
    local seen = {}
    local ids = {}
    local hitsLocked = false

    for dy = 0, h - 1 do
        local rowBase = (y + dy) * width + x + 1
        for dx = 0, w - 1 do
            local val = cells[rowBase + dx]
            if val ~= nil and val ~= ignoreId then
                if val == Grid.LOCKED then
                    hitsLocked = true
                elseif not seen[val] then
                    seen[val] = true
                    ids[#ids + 1] = val
                end
            end
        end
    end

    return ids, hitsLocked
end

function Grid:contactScore(x, y, w, h, ignoreId)
    local score = 0
    local width = self.width
    local height = self.height
    local cells = self.cells
    for dx = 0, w - 1 do
        local cx = x + dx
        if y == 0 then
            score = score + 1
        else
            local v = cells[(y - 1) * width + cx + 1]
            if v ~= nil and v ~= ignoreId then
                score = score + 1
            end
        end
        if y + h == height then
            score = score + 1
        else
            local v = cells[(y + h) * width + cx + 1]
            if v ~= nil and v ~= ignoreId then
                score = score + 1
            end
        end
    end
    for dy = 0, h - 1 do
        local cy = y + dy
        if x == 0 then
            score = score + 1
        else
            local v = cells[cy * width + (x - 1) + 1]
            if v ~= nil and v ~= ignoreId then
                score = score + 1
            end
        end
        if x + w == width then
            score = score + 1
        else
            local v = cells[cy * width + (x + w) + 1]
            if v ~= nil and v ~= ignoreId then
                score = score + 1
            end
        end
    end

    return score
end

function Grid.rectsOverlap(ax, ay, aw, ah, bx, by, bw, bh)
    return ax < (bx + bw) and (ax + aw) > bx and ay < (by + bh) and (ay + ah) > by
end

local rectsOverlap = Grid.rectsOverlap
function Grid:findFreeSlot(w, h, opts)
    opts = opts or {}
    local mode = opts.mode or "col_major"
    local ignoreId = opts.ignoreId
    local avoidRect = opts.avoidRect
    local avoidRect2 = opts.avoidRect2
    local strictAvoid = opts.strictAvoid == true
    local penaltyFn = opts.penaltyFn

    if w > self.width or h > self.height then
        return nil, nil
    end

    local maxX = self.width - w
    local maxY = self.height - h

    if mode == "first_fit" and penaltyFn == nil then
        for y = 0, maxY do
            for x = 0, maxX do
                if self:canPlace(x, y, w, h, ignoreId) then
                    local blocked = strictAvoid and (
                        (avoidRect ~= nil and rectsOverlap(x, y, w, h, avoidRect.x, avoidRect.y, avoidRect.w, avoidRect.h))
                        or (avoidRect2 ~= nil and rectsOverlap(x, y, w, h, avoidRect2.x, avoidRect2.y, avoidRect2.w, avoidRect2.h))
                    )
                    if not blocked then
                        return x, y
                    end
                end
            end
        end
        return nil, nil
    end

    if mode == "col_major" and avoidRect == nil and avoidRect2 == nil and penaltyFn == nil then
        for x = 0, maxX do
            for y = 0, maxY do
                if self:canPlace(x, y, w, h, ignoreId) then
                    return x, y
                end
            end
        end
        return nil, nil
    end

    if mode == "row_major" and avoidRect == nil and avoidRect2 == nil and penaltyFn == nil then
        for y = 0, maxY do
            for x = 0, maxX do
                if self:canPlace(x, y, w, h, ignoreId) then
                    return x, y
                end
            end
        end
        return nil, nil
    end

    local bestX, bestY
    local bestScore = -math.huge

    for x = 0, maxX do
        for y = 0, maxY do
            if self:canPlace(x, y, w, h, ignoreId) then
                local overlapsAvoid = (avoidRect ~= nil
                    and rectsOverlap(x, y, w, h, avoidRect.x, avoidRect.y, avoidRect.w, avoidRect.h))
                    or (avoidRect2 ~= nil
                        and rectsOverlap(x, y, w, h, avoidRect2.x, avoidRect2.y, avoidRect2.w, avoidRect2.h))

                if not (overlapsAvoid and strictAvoid) then
                    local score = 0
                    if overlapsAvoid then
                        score = score - 100000
                    end

                    if mode == "best_fit" then
                        score = score + self:contactScore(x, y, w, h, ignoreId) * 100 - x * 2 - y
                    elseif mode == "row_major" then
                        score = score - y * 1000 - x
                    else
                        score = score - x * 1000 - y
                    end

                    if penaltyFn then
                        score = score - penaltyFn(x, y, w, h)
                    end

                    if score > bestScore then
                        bestScore = score
                        bestX, bestY = x, y
                    end
                end
            end
        end
    end

    return bestX, bestY
end

function Grid:computeMetrics()
    local width = self.width
    local height = self.height
    local cells = self.cells

    local occupiedCells = 0
    local freeCells = 0
    local minX, minY = width, height
    local maxX, maxY = -1, -1

    for y = 0, height - 1 do
        local rowBase = y * width + 1
        for x = 0, width - 1 do
            if cells[rowBase + x] ~= nil then
                occupiedCells = occupiedCells + 1
                if x < minX then minX = x end
                if y < minY then minY = y end
                if x > maxX then maxX = x end
                if y > maxY then maxY = y end
            else
                freeCells = freeCells + 1
            end
        end
    end
    local heights = {}
    for x = 1, width do
        heights[x] = 0
    end

    local largestArea = 0
    local largestW = 0
    local largestH = 0

    for y = 0, height - 1 do
        local rowBase = y * width + 1
        for x = 1, width do
            if cells[rowBase + x - 1] == nil then
                heights[x] = heights[x] + 1
            else
                heights[x] = 0
            end
        end

        local stack = {}
        for x = 1, width + 1 do
            local curH = (x <= width) and heights[x] or 0
            while #stack > 0 and heights[stack[#stack]] > curH do
                local topIdx = stack[#stack]
                stack[#stack] = nil
                local hRect = heights[topIdx]
                local leftIdx = (#stack > 0) and stack[#stack] or 0
                local wRect = x - leftIdx - 1
                local area = wRect * hRect
                if area > largestArea then
                    largestArea = area
                    largestW = wRect
                    largestH = hRect
                end
            end
            stack[#stack + 1] = x
        end
    end
    local visited = {}
    local componentSizes = {}
    local maxComponent = 0
    local trappedCells = 0
    local qx, qy = {}, {}

    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local idx = y * width + x + 1
            if cells[idx] == nil and not visited[idx] then
                visited[idx] = true
                local head, tail = 1, 1
                qx[1], qy[1] = x, y

                while head <= tail do
                    local cx, cy = qx[head], qy[head]
                    head = head + 1

                    if cx > 0 then
                        local nIdx = cy * width + cx
                        if cells[nIdx] == nil and not visited[nIdx] then
                            visited[nIdx] = true
                            tail = tail + 1
                            qx[tail], qy[tail] = cx - 1, cy
                        end
                    end
                    if cx + 1 < width then
                        local nIdx = cy * width + cx + 2
                        if cells[nIdx] == nil and not visited[nIdx] then
                            visited[nIdx] = true
                            tail = tail + 1
                            qx[tail], qy[tail] = cx + 1, cy
                        end
                    end
                    if cy > 0 then
                        local nIdx = (cy - 1) * width + cx + 1
                        if cells[nIdx] == nil and not visited[nIdx] then
                            visited[nIdx] = true
                            tail = tail + 1
                            qx[tail], qy[tail] = cx, cy - 1
                        end
                    end
                    if cy + 1 < height then
                        local nIdx = (cy + 1) * width + cx + 1
                        if cells[nIdx] == nil and not visited[nIdx] then
                            visited[nIdx] = true
                            tail = tail + 1
                            qx[tail], qy[tail] = cx, cy + 1
                        end
                    end
                end

                componentSizes[#componentSizes + 1] = tail
                if tail > maxComponent then
                    maxComponent = tail
                end
            end
        end
    end
    local deadEnd1x1 = 0
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local idx = y * width + x + 1
            if cells[idx] == nil then
                local openNeighbors = 0
                if x > 0 and cells[idx - 1] == nil then openNeighbors = openNeighbors + 1 end
                if x + 1 < width and cells[idx + 1] == nil then openNeighbors = openNeighbors + 1 end
                if y > 0 and cells[idx - width] == nil then openNeighbors = openNeighbors + 1 end
                if y + 1 < height and cells[idx + width] == nil then openNeighbors = openNeighbors + 1 end
                if openNeighbors == 0 then
                    deadEnd1x1 = deadEnd1x1 + 1
                end
            end
        end
    end

    if #componentSizes > 1 then
        trappedCells = freeCells - maxComponent
    end
    local emptyTrailingCols = 0
    for x = width - 1, 0, -1 do
        local empty = true
        for y = 0, height - 1 do
            if cells[y * width + x + 1] ~= nil then
                empty = false
                break
            end
        end
        if empty then
            emptyTrailingCols = emptyTrailingCols + 1
        else
            break
        end
    end

    local emptyTrailingRows = 0
    for y = height - 1, 0, -1 do
        local empty = true
        local rowBase = y * width + 1
        for x = 0, width - 1 do
            if cells[rowBase + x] ~= nil then
                empty = false
                break
            end
        end
        if empty then
            emptyTrailingRows = emptyTrailingRows + 1
        else
            break
        end
    end

    local boundingW = (maxX >= minX) and (maxX - minX + 1) or 0
    local boundingH = (maxY >= minY) and (maxY - minY + 1) or 0

    return {
        occupiedCells = occupiedCells,
        freeCells = freeCells,
        largestFreeRectArea = largestArea,
        largestFreeRectW = largestW,
        largestFreeRectH = largestH,
        isolatedHoles = trappedCells + deadEnd1x1,
        trappedCells = trappedCells,
        emptyComponents = #componentSizes,
        emptyTrailingCols = emptyTrailingCols,
        emptyTrailingRows = emptyTrailingRows,
        boundingW = boundingW,
        boundingH = boundingH,
    }
end

return Grid
