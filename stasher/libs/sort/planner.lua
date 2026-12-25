local Grid = require("sort.grid")
local Slice = require("sort.slice")

local MovePlanner = {}
local function rectOverlapArea(ax, ay, aw, ah, bx, by, bw, bh)
    local x1 = math.max(ax, bx)
    local y1 = math.max(ay, by)
    local x2 = math.min(ax + aw, bx + bw)
    local y2 = math.min(ay + ah, by + bh)
    if x2 <= x1 or y2 <= y1 then
        return 0
    end
    return (x2 - x1) * (y2 - y1)
end

function MovePlanner.plan(spec)
    local stashW = spec.stashW
    local stashH = spec.stashH
    local movableItems = spec.movableItems or {}
    local lockedStashItems = spec.lockedStashItems or {}
    local targetPositions = spec.targetPositions or {}
    local bufferW = spec.bufferW ~= nil and spec.bufferW or 12
    local bufferH = spec.bufferH ~= nil and spec.bufferH or 5
    local bufferObstacles = spec.bufferObstacles or {}

    local stashGrid = Grid.new(stashW, stashH)
    for i = 1, #lockedStashItems do
        local l = lockedStashItems[i]
        stashGrid:lockRect(l.x, l.y, l.w, l.h)
    end

    local bufferGrid = nil
    local freeBufferCells = 0
    if bufferW > 0 and bufferH > 0 then
        bufferGrid = Grid.new(bufferW, bufferH)
        for i = 1, #bufferObstacles do
            local obs = bufferObstacles[i]
            bufferGrid:lockRect(obs.x, obs.y, obs.w or 1, obs.h or 1)
        end
        local bCells = bufferGrid.cells
        for i = 1, bufferW * bufferH do
            if bCells[i] == nil then
                freeBufferCells = freeBufferCells + 1
            end
        end
    end

    local itemsById = {}
    local stateById = {}
    for i = 1, #movableItems do
        local item = movableItems[i]
        itemsById[item.id] = item
        stateById[item.id] = {
            container = "stash",
            x = item.x,
            y = item.y,
            w = item.w,
            h = item.h,
        }
        if not stashGrid:place(item.id, item.x, item.y, item.w, item.h) then
            return {
                ok = false,
                reason = "invalid_initial_state",
                message = "The tab changed while it was read. Try again.",
            }
        end
    end

    local freeStashCells = 0
    do
        local sCells = stashGrid.cells
        for i = 1, stashW * stashH do
            if sCells[i] == nil then
                freeStashCells = freeStashCells + 1
            end
        end
    end

    local moves = {}
    local bufferCellUsage = 0
    local bufferItemCount = 0
    local peakBufferCells = 0
    local peakBufferItems = 0
    local stashOnlyMoves = 0
    local bufferTrips = 0
    local lastMovedX, lastMovedY = 0, 0
    local recentEvacuations = {}
    local epochStashEvac = {}
    local epochBufEvac = {}
    local epochReturnEvac = {}
    local epochFallbackUsed = false

    local function resetEpochCaps()
        epochStashEvac = {}
        epochBufEvac = {}
        epochReturnEvac = {}
        epochFallbackUsed = false
    end

    local function isAtTarget(id)
        local st = stateById[id]
        local t = targetPositions[id]
        return st.container == "stash" and t ~= nil and st.x == t.x and st.y == t.y
    end
    local unplacedTargetHeat = {}
    for i = 1, stashW * stashH do
        unplacedTargetHeat[i] = 0
    end

    local function addTargetHeat(id, delta)
        local st = stateById[id]
        local t = targetPositions[id]
        if st == nil or t == nil then
            return
        end
        local x0 = math.max(0, t.x)
        local y0 = math.max(0, t.y)
        local x1 = math.min(stashW - 1, t.x + st.w - 1)
        local y1 = math.min(stashH - 1, t.y + st.h - 1)
        for cy = y0, y1 do
            local rowBase = cy * stashW + 1
            for cx = x0, x1 do
                unplacedTargetHeat[rowBase + cx] = unplacedTargetHeat[rowBase + cx] + delta
            end
        end
    end

    for i = 1, #movableItems do
        local id = movableItems[i].id
        if not isAtTarget(id) then
            addTargetHeat(id, 1)
        end
    end

    local function executeMove(id, toContainer, tx, ty)
        local st = stateById[id]
        local item = itemsById[id]
        local t = targetPositions[id]
        local wasAtTarget = (st.container == "stash" and t ~= nil and st.x == t.x and st.y == t.y)
        local area = st.w * st.h

        if st.container == "stash" then
            stashGrid:remove(id, st.x, st.y, st.w, st.h)
            freeStashCells = freeStashCells + area
        else
            bufferGrid:remove(id, st.x, st.y, st.w, st.h)
            freeBufferCells = freeBufferCells + area
            bufferCellUsage = bufferCellUsage - area
            bufferItemCount = bufferItemCount - 1
        end

        local ok
        if toContainer == "stash" then
            ok = stashGrid:place(id, tx, ty, st.w, st.h)
            freeStashCells = freeStashCells - area
        else
            ok = bufferGrid:place(id, tx, ty, st.w, st.h)
            freeBufferCells = freeBufferCells - area
            bufferCellUsage = bufferCellUsage + area
            bufferItemCount = bufferItemCount + 1
            if bufferCellUsage > peakBufferCells then peakBufferCells = bufferCellUsage end
            if bufferItemCount > peakBufferItems then peakBufferItems = bufferItemCount end
        end

        if not ok then
            error(("MovePlanner internal invariant failure placing %s into %s (%d,%d)"):format(
                tostring(id), toContainer, tx, ty
            ))
        end

        if st.container == "stash" and toContainer == "stash" then
            stashOnlyMoves = stashOnlyMoves + 1
        elseif st.container == "stash" and toContainer == "buffer" then
            bufferTrips = bufferTrips + 1
        end

        moves[#moves + 1] = {
            itemId = id,
            metaPath = item.metaPath,
            name = item.name,
            w = st.w,
            h = st.h,
            rarity = item.rarity,
            fromContainer = st.container,
            fromX = st.x,
            fromY = st.y,
            toContainer = toContainer,
            toX = tx,
            toY = ty,
            isDirectToTarget = (toContainer == "stash" and t ~= nil and tx == t.x and ty == t.y),
        }

        st.container = toContainer
        st.x = tx
        st.y = ty

        local nowAtTarget = (toContainer == "stash" and t ~= nil and tx == t.x and ty == t.y)
        if wasAtTarget ~= nowAtTarget then
            addTargetHeat(id, nowAtTarget and -1 or 1)
        end
        if nowAtTarget then
            resetEpochCaps()
        end
    end

    local function countUnplaced()
        local n = 0
        for i = 1, #movableItems do
            if not isAtTarget(movableItems[i].id) then
                n = n + 1
            end
        end
        return n
    end

    local function unplacedOverlapPenalty(x, y, w, h, skipId)
        local penalty = 0
        local x0 = math.max(0, x)
        local y0 = math.max(0, y)
        local x1 = math.min(stashW - 1, x + w - 1)
        local y1 = math.min(stashH - 1, y + h - 1)
        for cy = y0, y1 do
            local rowBase = cy * stashW + 1
            for cx = x0, x1 do
                penalty = penalty + unplacedTargetHeat[rowBase + cx]
            end
        end
        penalty = penalty * 10

        if skipId ~= nil and not isAtTarget(skipId) then
            local skipT = targetPositions[skipId]
            local skipSt = stateById[skipId]
            if skipT ~= nil and skipSt ~= nil then
                penalty = penalty - rectOverlapArea(x, y, w, h, skipT.x, skipT.y, skipSt.w, skipSt.h) * 10
            end
        end
        return penalty
    end

    local maxSteps = math.max(500, #movableItems * 14)
    local step = 0

    local function tryPhase2And3a(candidates, useEpochCaps)
        local largestBlocked = { w = 1, h = 1 }
        local blockedByEpoch = false

        for cIdx = 1, #candidates do
            Slice.tick()
            local cand = candidates[cIdx]
            local t = cand.target
            local avoidRect = { x = t.x, y = t.y, w = cand.item.w, h = cand.item.h }

            if useEpochCaps then
                table.sort(cand.blockers, function(ba, bb)
                    local sa, sb = stateById[ba], stateById[bb]
                    local aa, ab = sa.w * sa.h, sb.w * sb.h
                    if aa ~= ab then return aa > ab end
                    return tostring(ba) < tostring(bb)
                end)
            end

            for bIdx = 1, #cand.blockers do
                local bId = cand.blockers[bIdx]
                local bSt = stateById[bId]
                if (bSt.w * bSt.h) > (largestBlocked.w * largestBlocked.h) then
                    largestBlocked = { w = bSt.w, h = bSt.h }
                end
                if not useEpochCaps or (epochStashEvac[bId] or 0) < 2 then
                    local sx, sy = stashGrid:findFreeSlot(bSt.w, bSt.h, {
                        mode = "best_fit",
                        avoidRect = avoidRect,
                        strictAvoid = true,
                        penaltyFn = function(px, py, pw, ph)
                            return unplacedOverlapPenalty(px, py, pw, ph, bId)
                        end,
                    })

                    if sx ~= nil then
                        local evacKey = tostring(bId) .. ":S:" .. sx .. ":" .. sy
                        if (recentEvacuations[evacKey] or 0) < 2 then
                            recentEvacuations[evacKey] = (recentEvacuations[evacKey] or 0) + 1
                            epochStashEvac[bId] = (epochStashEvac[bId] or 0) + 1
                            executeMove(bId, "stash", sx, sy)
                            lastMovedX, lastMovedY = sx, sy
                            return true, largestBlocked, blockedByEpoch
                        end
                    end
                else
                    blockedByEpoch = true
                end
                local bItem = itemsById[bId]
                if bufferGrid ~= nil and (bItem == nil or bItem.allowBuffer ~= false) then
                    if not useEpochCaps or (epochBufEvac[bId] or 0) < 1 then
                        local bx, by = bufferGrid:findFreeSlot(bSt.w, bSt.h, { mode = "best_fit" })
                        if bx ~= nil then
                            epochBufEvac[bId] = (epochBufEvac[bId] or 0) + 1
                            executeMove(bId, "buffer", bx, by)
                            lastMovedX, lastMovedY = bSt.x, bSt.y
                            return true, largestBlocked, blockedByEpoch
                        end
                    else
                        blockedByEpoch = true
                    end
                end
            end
        end
        if bufferGrid ~= nil then
            for i = 1, #movableItems do
                local item = movableItems[i]
                local st = stateById[item.id]
                if st.container == "buffer" then
                    if useEpochCaps and ((epochReturnEvac[item.id] or 0) >= 1 or (epochBufEvac[item.id] or 0) >= 1) then
                        blockedByEpoch = true
                    else
                        local sx, sy = stashGrid:findFreeSlot(st.w, st.h, {
                            mode = "best_fit",
                            penaltyFn = function(px, py, pw, ph)
                                return unplacedOverlapPenalty(px, py, pw, ph, item.id)
                            end,
                        })
                        if sx ~= nil then
                            local evacKey = tostring(item.id) .. ":R:" .. sx .. ":" .. sy
                            if (recentEvacuations[evacKey] or 0) < 2 then
                                recentEvacuations[evacKey] = (recentEvacuations[evacKey] or 0) + 1
                                epochReturnEvac[item.id] = (epochReturnEvac[item.id] or 0) + 1
                                executeMove(item.id, "stash", sx, sy)
                                return true, largestBlocked, blockedByEpoch
                            end
                        end
                    end
                end
            end
        end

        return false, largestBlocked, blockedByEpoch
    end

    while step < maxSteps do
        Slice.tick()
        step = step + 1
        local movedDirect = false
        local bestBufId, bestBufScore = nil, -math.huge
        for i = 1, #movableItems do
            local item = movableItems[i]
            local st = stateById[item.id]
            if st.container == "buffer" then
                local t = targetPositions[item.id]
                if stashGrid:canPlace(t.x, t.y, item.w, item.h, nil) then
                    local area = item.w * item.h
                    local dist = math.abs(t.x - lastMovedX) + math.abs(t.y - lastMovedY)
                    local score = area * 100 - dist
                    if score > bestBufScore then
                        bestBufScore = score
                        bestBufId = item.id
                    end
                end
            end
        end

        if bestBufId ~= nil then
            local t = targetPositions[bestBufId]
            executeMove(bestBufId, "stash", t.x, t.y)
            lastMovedX, lastMovedY = t.x, t.y
            movedDirect = true
        else
            local bestStashId, bestStashScore = nil, -math.huge
            for i = 1, #movableItems do
                Slice.tick()
                local item = movableItems[i]
                local st = stateById[item.id]
                if st.container == "stash" and not isAtTarget(item.id) then
                    local t = targetPositions[item.id]
                    if stashGrid:canPlace(t.x, t.y, item.w, item.h, item.id) then
                        local freedValue = 0
                        for j = 1, #movableItems do
                            local other = movableItems[j]
                            if other.id ~= item.id and not isAtTarget(other.id) then
                                local ot = targetPositions[other.id]
                                local ov = rectOverlapArea(st.x, st.y, st.w, st.h, ot.x, ot.y, other.w, other.h)
                                if ov > 0 then
                                    local bonus = (stateById[other.id].container == "buffer") and 4 or 1
                                    freedValue = freedValue + ov * bonus
                                end
                            end
                        end
                        local dist = math.abs(st.x - lastMovedX) + math.abs(st.y - lastMovedY)
                        local score = freedValue * 50 + (item.w * item.h) * 5 - dist
                        if score > bestStashScore then
                            bestStashScore = score
                            bestStashId = item.id
                        end
                    end
                end
            end

            if bestStashId ~= nil then
                local t = targetPositions[bestStashId]
                executeMove(bestStashId, "stash", t.x, t.y)
                lastMovedX, lastMovedY = t.x, t.y
                movedDirect = true
            end
        end

        if not movedDirect then
            if countUnplaced() == 0 then
                return {
                    ok = true,
                    moves = moves,
                    totalMoves = #moves,
                    stashOnlyMoves = stashOnlyMoves,
                    bufferTrips = bufferTrips,
                    peakBufferCells = peakBufferCells,
                    peakBufferItems = peakBufferItems,
                }
            end
            local candidates = {}
            for i = 1, #movableItems do
                local item = movableItems[i]
                if not isAtTarget(item.id) then
                    local t = targetPositions[item.id]
                    local blockers, hitsLocked = stashGrid:getOverlapping(t.x, t.y, item.w, item.h, item.id)
                    if hitsLocked then
                        return {
                            ok = false,
                            reason = "target_hits_locked",
                            message = "A locked item is in the way.",
                        }
                    end

                    local blockerArea = 0
                    for b = 1, #blockers do
                        local bSt = stateById[blockers[b]]
                        blockerArea = blockerArea + bSt.w * bSt.h
                    end

                    local inBuffer = (stateById[item.id].container == "buffer") and 1 or 0
                    candidates[#candidates + 1] = {
                        item = item,
                        target = t,
                        blockers = blockers,
                        blockerCount = #blockers,
                        blockerArea = blockerArea,
                        inBuffer = inBuffer,
                    }
                end
            end

            table.sort(candidates, function(a, b)
                if a.inBuffer ~= b.inBuffer then return a.inBuffer > b.inBuffer end
                if a.blockerCount ~= b.blockerCount then return a.blockerCount < b.blockerCount end
                if a.blockerArea ~= b.blockerArea then return a.blockerArea < b.blockerArea end
                local aa, ab = a.item.w * a.item.h, b.item.w * b.item.h
                if aa ~= ab then return aa > ab end
                return tostring(a.item.id) < tostring(b.item.id)
            end)

            local evacuated, largestBlockedSize, epochBlockedAny = tryPhase2And3a(candidates, true)
            local windowCandLimit = math.min(#candidates, 16)
            if not evacuated and bufferGrid ~= nil and freeBufferCells > 0 then
                local bestWin = nil
                local bestWinCost = math.huge
                local seenBlockers3b = {}

                for cIdx = 1, windowCandLimit do
                    Slice.tick()
                    local cand = candidates[cIdx]
                    local t = cand.target
                    local avoidRect = { x = t.x, y = t.y, w = cand.item.w, h = cand.item.h }

                    for bIdx = 1, #cand.blockers do
                        local bId = cand.blockers[bIdx]
                        if not seenBlockers3b[bId] then
                            seenBlockers3b[bId] = true
                            local bSt = stateById[bId]
                            local bw, bh = bSt.w, bSt.h

                            for wy = 0, stashH - bh do
                                Slice.tick()
                                for wx = 0, stashW - bw do
                                    if rectOverlapArea(wx, wy, bw, bh, avoidRect.x, avoidRect.y, avoidRect.w, avoidRect.h) == 0 then
                                        local ovIds, hitsLocked = stashGrid:getOverlapping(wx, wy, bw, bh, bId)
                                        if not hitsLocked and #ovIds > 0 and #ovIds <= 6 and (#ovIds * 10) < bestWinCost then
                                            local needArea = 0
                                            local bufferAllowed = true
                                            local baseCost = #ovIds * 10
                                            for k = 1, #ovIds do
                                                local ovId = ovIds[k]
                                                local ovItem = itemsById[ovId]
                                                if ovItem ~= nil and ovItem.allowBuffer == false then
                                                    bufferAllowed = false
                                                    break
                                                end
                                                local ovSt = stateById[ovId]
                                                needArea = needArea + (ovSt.w * ovSt.h)
                                                if isAtTarget(ovId) then
                                                    baseCost = baseCost + 5
                                                end
                                            end

                                            if bufferAllowed and needArea <= freeBufferCells and baseCost < bestWinCost then
                                                local evacKey = tostring(bId) .. ":W:" .. wx .. ":" .. wy
                                                if (recentEvacuations[evacKey] or 0) < 2 then
                                                    local testBuf = bufferGrid:clone()
                                                    local bufPlan = {}
                                                    local allFit = true
                                                    for k = 1, #ovIds do
                                                        local ovId = ovIds[k]
                                                        local ovSt = stateById[ovId]
                                                        local bx, by = testBuf:findFreeSlot(ovSt.w, ovSt.h, { mode = "best_fit" })
                                                        if bx == nil then
                                                            allFit = false
                                                            break
                                                        end
                                                        testBuf:place(ovId, bx, by, ovSt.w, ovSt.h)
                                                        bufPlan[k] = { id = ovId, bx = bx, by = by }
                                                    end

                                                    if allFit then
                                                        bestWinCost = baseCost
                                                        bestWin = {
                                                            bId = bId,
                                                            wx = wx,
                                                            wy = wy,
                                                            evacKey = evacKey,
                                                            bufPlan = bufPlan,
                                                        }
                                                        if bestWinCost <= 10 then
                                                            break
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                                if bestWinCost <= 10 then break end
                            end
                        end
                        if bestWinCost <= 10 then break end
                    end
                    if bestWinCost <= 10 then break end
                end

                if bestWin ~= nil then
                    recentEvacuations[bestWin.evacKey] = (recentEvacuations[bestWin.evacKey] or 0) + 1
                    for k = 1, #bestWin.bufPlan do
                        local stepItem = bestWin.bufPlan[k]
                        executeMove(stepItem.id, "buffer", stepItem.bx, stepItem.by)
                    end
                    executeMove(bestWin.bId, "stash", bestWin.wx, bestWin.wy)
                    lastMovedX, lastMovedY = bestWin.wx, bestWin.wy
                    evacuated = true
                end
            end
            if not evacuated and freeStashCells > 0 then
                local bestInGrid = nil
                local bestInGridCost = math.huge
                local seenBlockers3c = {}

                for cIdx = 1, windowCandLimit do
                    Slice.tick()
                    local cand = candidates[cIdx]
                    local t = cand.target
                    local avoidRect = { x = t.x, y = t.y, w = cand.item.w, h = cand.item.h }

                    for bIdx = 1, #cand.blockers do
                        local bId = cand.blockers[bIdx]
                        if not seenBlockers3c[bId] then
                            seenBlockers3c[bId] = true
                            local bSt = stateById[bId]
                            local bw, bh = bSt.w, bSt.h

                            for wy = 0, stashH - bh do
                                Slice.tick()
                                for wx = 0, stashW - bw do
                                    if rectOverlapArea(wx, wy, bw, bh, avoidRect.x, avoidRect.y, avoidRect.w, avoidRect.h) == 0 then
                                        local ovIds, hitsLocked = stashGrid:getOverlapping(wx, wy, bw, bh, bId)
                                        if not hitsLocked and #ovIds > 0 and #ovIds <= 4 and (#ovIds * 10) < bestInGridCost then
                                            local baseCost = #ovIds * 10
                                            for k = 1, #ovIds do
                                                if isAtTarget(ovIds[k]) then
                                                    baseCost = baseCost + 5
                                                end
                                            end

                                            if baseCost < bestInGridCost then
                                                local evacKey = tostring(bId) .. ":IG:" .. wx .. ":" .. wy
                                                if (recentEvacuations[evacKey] or 0) < 2 then
                                                    local simGrid = stashGrid:clone()
                                                    local windowRect = { x = wx, y = wy, w = bw, h = bh }
                                                    local slidePlan = {}
                                                    local allFit = true
                                                    for k = 1, #ovIds do
                                                        local ovId = ovIds[k]
                                                        local ovSt = stateById[ovId]
                                                        simGrid:remove(ovId, ovSt.x, ovSt.y, ovSt.w, ovSt.h)
                                                        local sx, sy = simGrid:findFreeSlot(ovSt.w, ovSt.h, {
                                                            mode = "first_fit",
                                                            avoidRect = avoidRect,
                                                            avoidRect2 = windowRect,
                                                            strictAvoid = true,
                                                        })
                                                        if sx == nil then
                                                            allFit = false
                                                            break
                                                        end
                                                        simGrid:place(ovId, sx, sy, ovSt.w, ovSt.h)
                                                        slidePlan[k] = { id = ovId, sx = sx, sy = sy }
                                                    end

                                                    if allFit then
                                                        bestInGridCost = baseCost
                                                        bestInGrid = {
                                                            bId = bId,
                                                            wx = wx,
                                                            wy = wy,
                                                            evacKey = evacKey,
                                                            slidePlan = slidePlan,
                                                        }
                                                        if bestInGridCost <= 10 then
                                                            break
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                                if bestInGridCost <= 10 then break end
                            end
                        end
                        if bestInGridCost <= 10 then break end
                    end
                    if bestInGridCost <= 10 then break end
                end

                if bestInGrid ~= nil then
                    recentEvacuations[bestInGrid.evacKey] = (recentEvacuations[bestInGrid.evacKey] or 0) + 1
                    for k = 1, #bestInGrid.slidePlan do
                        local stepItem = bestInGrid.slidePlan[k]
                        executeMove(stepItem.id, "stash", stepItem.sx, stepItem.sy)
                    end
                    executeMove(bestInGrid.bId, "stash", bestInGrid.wx, bestInGrid.wy)
                    lastMovedX, lastMovedY = bestInGrid.wx, bestInGrid.wy
                    evacuated = true
                end
            end

            if not evacuated and epochBlockedAny and not epochFallbackUsed then
                epochFallbackUsed = true
                epochStashEvac = {}
                epochBufEvac = {}
                epochReturnEvac = {}
                evacuated = tryPhase2And3a(candidates, false)
            end

            if not evacuated then
                local msg
                if bufferGrid == nil then
                    msg = ("No room to rearrange: free a %dx%d spot in the tab."):format(
                        largestBlockedSize.w, largestBlockedSize.h
                    )
                else
                    msg = ("Free a %dx%d spot in your inventory so items can be parked there."):format(
                        largestBlockedSize.w, largestBlockedSize.h
                    )
                end
                return {
                    ok = false,
                    reason = "insufficient_buffer",
                    neededSize = largestBlockedSize,
                    message = msg,
                    partialMoves = #moves,
                }
            end
        end
    end

    return {
        ok = false,
        reason = "step_limit_exceeded",
        message = "No way found to rearrange this tab. Free some room and try again.",
    }
end

return MovePlanner
