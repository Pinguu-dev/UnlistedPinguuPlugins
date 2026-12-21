local Set = require("bot.vaaltemple.set")
local Data = require("bot.vaaltemple.data")
local Grid = require("bot.vaaltemple.grid")

local Solver = {}

Solver.cfg = {}
Solver.errors = {}

local band = bit32.band

local function log(text)
    if Solver.cfg.debug_log then core.log("VaalTemple solver: " .. text) end
end

local function fail(text)
    Solver.errors[#Solver.errors + 1] = text
    core.log_warning("VaalTemple solver: " .. text)
end

local function base(id)
    return Data.base_of(id)
end

function Solver.ReadGameState(t)
    return Grid.FromGameState(t), Data.ReadGameState_Cards(t), Data.ReadGameState_Medallions(t)
end

function Solver.FindCard(cards, room)
    local b = Data.PlaceableBase[room.Id]
    for card in cards:iter() do
        if card.room.Id == b then return card end
    end
    return nil
end

function Solver.FindCardAt(cards, room, grid, pos)
    local b = Data.PlaceableBase[room.Id]
    for card in cards:iter() do
        if card.room.Id == b and grid:placeable(pos, card) then return card end
    end
    return nil
end

function Solver.RemainingAfterPlacements(cards, actions)
    for _, a in ipairs(actions) do
        if a.type == "Placement" then
            local fallback
            for c in cards:iter() do
                if a.card.room == c.room and a.card.flags == c.flags then
                    if c.isMedallion then
                        fallback = c
                    else
                        cards = cards:without(c)
                        fallback = nil
                        break
                    end
                end
            end
            if fallback ~= nil then cards = cards:without(fallback) end
        end
    end
    return cards
end

function Solver.Solve(grid, planned, cards, medallions)
    Solver.errors = {}
    log("solving grid: " .. grid:serialize())
    for card in cards:iter() do
        if card.room.IsRewardRoom then
            log("ignoring reward room card " .. card.room.Id)
            cards = cards:without(card)
        end
        if Solver.cfg.block_synthflesh and card.room.Id == "SynthfleshLab" then
            log("ignoring blocked SynthfleshLab card")
            cards = cards:without(card)
        end
    end
    local t0 = core.get_update_time()
    local actions, result = Solver._Solve(grid, planned, cards, medallions)
    core.log(string.format("VaalTemple solver: %d actions (%.1f ms)", #actions, core.get_update_time() - t0))
    for i, a in ipairs(actions) do
        if a.type == "Placement" then
            core.log(string.format("VaalTemple solver: %d placement %s at (%d, %d): %s", i, a.card.room.Id, a.x, a.y, tostring(a.reason)))
        elseif a.type == "InstantMedallion" then
            core.log(string.format("VaalTemple solver: %d medallion %s: %s", i, a.medallion.medallion.Id, tostring(a.reason)))
        elseif a.type == "TileMedallion" then
            core.log(string.format("VaalTemple solver: %d medallion %s at (%d, %d): %s", i, a.medallion.medallion.Id, a.x, a.y, tostring(a.reason)))
        end
    end
    return actions, result
end

function Solver._Solve(grid, planned, cards, medallions)
    if Solver.cfg.unplanned then
        log("solving in unplanned mode")
        return Solver.SolveUnplanned(grid, cards, medallions)
    end
    local starting = cards
    local actions, result = {}, grid
    local rerolled = false
    local function update(a, r)
        result = r
        for _, action in ipairs(a) do
            if rerolled and action.type == "Placement" then error("tried to add a placement after rerolling") end
            actions[#actions + 1] = action
            cards = cards:without(action.card)
            medallions = medallions:without(action.medallion)
            if action.medallion ~= nil and action.medallion.medallion.Id == "RerollHand" then rerolled = true end
        end
    end
    update(Solver.PlacePlanned(result, planned, cards))
    if Solver.cfg.use_reroll_hand then
        local hand = Solver.RemainingAfterPlacements(starting, actions):filter(function(c) return not c.isMedallion end)
        if not hand:empty() and not hand:any(function(c) return c.room.IsRewardRoom end) and hand:size() >= (Solver.cfg.min_cards_reroll or 3) then
            for m in medallions:iter() do
                if m.medallion.Id == "RerollHand" then
                    update({ Data.InstantMedallion(m, "RerollAfterPlanned") }, result)
                    return actions, result
                end
            end
        end
    end
    local safe = Solver.PlannedProtection(result, planned)
    if Solver.cfg.architect_moving then
        update(Solver.PathToArchitect(result, planned, cards, safe))
    end
    if Solver.cfg.center_trash then
        update(Solver.FillCenterWithTrash(result, planned, cards, Solver.cfg.center_trash_radius or 3, safe))
    end
    return actions, result
end

function Solver.WouldPreventArchitectSpawn(grid, planned, pos)
    local pa = planned:find(function(t) return t.room.Id == "Architect" end)
    if pa == nil then return false end
    local ca = grid:find(function(t) return t.room.Id == "Architect" end)
    if ca ~= nil and pa.x == ca.x and pa.y == ca.y then return false end
    if pos.x == pa.x and pos.y == pa.y then return true end
    for _, _, adj in planned:adjacent(pa) do
        if adj.x == pos.x and adj.y == pos.y then return true end
    end
    return false
end

function Solver.GetOrderedSnakes(planned)
    local snakes = {}
    for _, _, start in planned:connected(planned:entrance()) do
        local snake = {}
        planned:flood(start, Set({ planned:entrance() }), function(tile)
            if tile.room.Id ~= "Architect" then snake[#snake + 1] = tile end
            return true
        end)
        snakes[#snakes + 1] = snake
    end
    table.sort(snakes, function(a, b) return #a > #b end)
    return snakes
end

function Solver.PlacePlanned(grid, planned, cards)
    local actions = {}
    local snakes = Solver.GetOrderedSnakes(planned)
    for i, snake in ipairs(snakes) do log("snake " .. i .. ": " .. #snake .. " tiles") end
    local getDependency, russianMap = Solver.BuildDependencyGraph(grid, planned)

    local function getCurrentRussians()
        local currentSnakes = grid:flood(grid:entrance(), nil, function(t)
            local p = planned:get(t.x, t.y)
            return base(p.room.Id):contains(t.room.Id)
        end):without(grid:entrance())
        return Set(function(set)
            for _, snake in ipairs(snakes) do
                for _, tile in ipairs(snake) do
                    local g = grid:get(tile.x, tile.y)
                    if currentSnakes:contains(g) then
                    elseif russianMap[tile] == nil then
                    else
                        set = set + Solver.GetCurrentlyPlacedRussians(grid, tile, currentSnakes, russianMap)
                        break
                    end
                end
            end
            return set
        end)
    end

    local currentRussians = getCurrentRussians()

    local function wouldLoop(pos, card, snake, russian)
        local placedSnake = Set(function(set)
            for _, tile in ipairs(snake) do
                local t = grid:get(tile.x, tile.y)
                if base(tile.room.Id):contains(t.room.Id) then set:add(t) else break end
            end
        end)
        local avoid = grid:flood(grid:entrance(), placedSnake, nil):without(grid:entrance())
        local placedRussians = Set(function(set)
            if russian ~= nil then
                for _, step in ipairs(russian.steps) do
                    local t = grid:get(step.x, step.y)
                    if base(t.room.Id):contains(step.room.Id) then set:add(t) end
                end
            end
        end) + currentRussians
        local unreachable = grid:all():filter(function(t) return t.room.Id ~= "Nothing" end):difference(grid:reachable())
        local acceptable = (placedSnake + (placedRussians + unreachable - avoid)):with(grid:entrance())
        local hypothetical = Data.CardAtTile(pos, card)
        for _, _, adj in grid:adjacent(pos) do
            if not acceptable:contains(adj) and Data.WouldConnect(adj, hypothetical) then return adj end
        end
        return nil
    end

    local function rebuild()
        getDependency, russianMap = Solver.BuildDependencyGraph(grid, planned)
        currentRussians = getCurrentRussians()
    end

    for _, snake in ipairs(snakes) do
        for _, tile in ipairs(snake) do
            local current = grid:get(tile.x, tile.y)
            local b = base(tile.room.Id)
            if b:contains(current.room.Id) then
            elseif current.room.Id ~= "Nothing" then
                log(string.format("different room %s at (%d, %d) in the snake instead of %s", current.room.Id, tile.x, tile.y, tile.room.Id))
                break
            else
                local dependency = getDependency(tile)
                if dependency ~= nil then
                    log(string.format("skipping %s at (%d, %d), depends on %s at (%d, %d)", tile.room.Id, tile.x, tile.y, dependency.room.Id, dependency.x, dependency.y))
                    break
                end
                if Solver.WouldPreventArchitectSpawn(grid, planned, tile) then
                    log(string.format("placing %s at (%d, %d) would prevent the planned Architect spawn", tile.room.Id, tile.x, tile.y))
                    break
                end
                local completed = grid:flood(grid:entrance(), nil, function(t)
                    local p = planned:get(t.x, t.y)
                    return base(p.room.Id):contains(t.room.Id)
                end):without(grid:entrance())
                local placed = false
                if russianMap[tile] ~= nil then
                    if grid:placeable(tile, Data.SampleCard(Data.PlaceableBase[tile.room.Id] or tile.room.Id)) then
                        local card = Solver.FindCardAt(cards, tile.room, grid, tile)
                        if card ~= nil then
                            for russian in russianMap[tile]:iter() do
                                local loopTile = wouldLoop(tile, card, snake, russian)
                                if loopTile == nil then
                                    grid = grid:place(tile, card)
                                    cards = cards:without(card)
                                    actions[#actions + 1] = Data.Placement(tile, card, "Russian")
                                    placed = true
                                    rebuild()
                                    break
                                end
                            end
                        end
                    else
                        for russian in russianMap[tile]:iter() do
                            local stepped = false
                            local i = #russian.steps
                            while i > 0 do
                                local step = russian.steps[i]
                                if step == nil then break end
                                local stepDone = false
                                local g = grid:get(step.x, step.y)
                                if base(g.room.Id):contains(step.room.Id) then
                                    if not grid:connecting(g, grid:entrance(), completed) then
                                        stepped = true
                                        break
                                    end
                                elseif g.room.Id ~= "Nothing" then
                                    break
                                else
                                    local card = Solver.FindCardAt(cards, step.room, grid, step)
                                    if card ~= nil then
                                        local loopTile = wouldLoop(step, card, snake, russian)
                                        if loopTile == nil then
                                            local future = grid:place(step, card)
                                            local nxt = russian.steps[i + 1] or tile
                                            if future:extends(step, nxt, Data.SampleCard(Data.PlaceableBase[nxt.room.Id] or nxt.room.Id)) then
                                                grid = future
                                                cards = cards:without(card)
                                                stepped = true
                                                stepDone = true
                                                actions[#actions + 1] = Data.Placement(step, card, "Russian")
                                                rebuild()
                                                i += 1
                                            end
                                        end
                                    end
                                end
                                if not stepDone then i -= 1 end
                            end
                            if stepped then
                                local card = Solver.FindCardAt(cards, tile.room, grid, tile)
                                if card ~= nil then
                                    local loopTile = wouldLoop(tile, card, snake, russian)
                                    if loopTile == nil then
                                        grid = grid:place(tile, card)
                                        cards = cards:without(card)
                                        actions[#actions + 1] = Data.Placement(tile, card, "Russian")
                                        placed = true
                                        rebuild()
                                    end
                                end
                            end
                        end
                    end
                end
                if not placed then
                    for card in cards:iter() do
                        if b:contains(card.room.Id) then
                            local loopTile = wouldLoop(tile, card, snake, nil)
                            if loopTile ~= nil then
                                log(string.format("%s at (%d, %d) would loop with %s at (%d, %d)", tile.room.Id, tile.x, tile.y, loopTile.room.Id, loopTile.x, loopTile.y))
                                break
                            end
                            if grid:placeable(tile, card) then
                                grid = grid:place(tile, card)
                                cards = cards:without(card)
                                actions[#actions + 1] = Data.Placement(tile, card, "Planned")
                                placed = true
                                rebuild()
                                break
                            end
                            log(string.format("could not place %s at (%d, %d), not placeable", card.room.Id, tile.x, tile.y))
                            break
                        end
                    end
                end
                if not placed then break end
            end
        end
    end
    return actions, grid
end

function Solver.BuildDependencyGraph(grid, planned)
    local completed = planned:flood(planned:entrance(), nil, function(tile)
        return base(tile.room.Id):contains(grid:get(tile.x, tile.y).room.Id)
    end)
    local dependencies = {}

    local function check(dependent, dependency)
        local queue = { dependent }
        local visited = Set({ dependent })
        while #queue > 0 do
            local current = table.remove(queue)
            if dependencies[current] ~= nil then
                if dependencies[current]:contains(dependency) then return true end
                for d in dependencies[current]:iter() do
                    if not visited:contains(d) then
                        visited:add(d)
                        queue[#queue + 1] = d
                    end
                end
            end
        end
        return false
    end

    local function depend(dependent, dependency)
        if dependent == dependency then error("trying to depend on itself") end
        if check(dependency, dependent) then
            fail(string.format("circular dependency: %s (%d, %d) already depends on %s (%d, %d)", dependency.room.Id, dependency.x, dependency.y, dependent.room.Id, dependent.x, dependent.y))
        end
        if dependencies[dependent] == nil then dependencies[dependent] = Set() end
        dependencies[dependent]:add(dependency)
    end

    local russianMap = {}
    local sacChamber = planned:find(function(t) return t.room.Id == "SacrificialChamber" end)
    local withSacChamber = Set()
    local architect = planned:find(function(t) return t.room.Id == "Architect" end)
    if architect == nil then error("the plan has no Architect") end
    local withArchitect = Set()

    for _, _, start in planned:adjacent(planned:entrance()) do
        local state = Grid()
        local visited = Set()
        planned:flood(start, Set({ planned:entrance() }), function(tile)
            local b = Data.PlaceableBase[tile.room.Id] or tile.room.Id
            state = state:place(tile, Data.SampleCard(b))
            for _, _, con in planned:connected(tile) do
                if not visited:contains(con) then
                    visited:add(tile)
                    depend(con, tile)
                    if not completed:contains(con) and not state:extends(tile, con, Data.SampleCard(Data.PlaceableBase[con.room.Id] or con.room.Id)) then
                        local russians = Data.GetRussianTechTiles(state, con)
                        if not russians:empty() then
                            if russianMap[con] ~= nil then
                                fail(string.format("multiple Russian pairings for %s at (%d, %d)", con.room.Id, con.x, con.y))
                            end
                            russianMap[con] = russians
                            for russian in russians:iter() do
                                for _, step in ipairs(russian.steps) do
                                    if step.room.Id == "SacrificialChamber" then withSacChamber:add(russian) end
                                    if math.abs(step.x - architect.x) + math.abs(step.y - architect.y) == 1 then withArchitect:add(russian) end
                                    if Data.WouldConnect(step, planned:entrance()) then
                                        russians:remove(russian)
                                        break
                                    end
                                    local s = planned:get(step.x, step.y)
                                    if completed:contains(s) and not base(s.room.Id):contains(step.room.Id) then
                                        russians:remove(russian)
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
            return true
        end)
    end

    local processed = {}
    while true do
        local changed = false
        for target, russians in pairs(russianMap) do
            for russian in russians:iter() do
                for _, step in ipairs(russian.steps) do
                    local p = planned:get(step.x, step.y)
                    if check(planned:get(russian.following.x, russian.following.y), p) then
                        russians:remove(russian)
                        break
                    end
                    for _, preceding in ipairs(russian.preceding) do
                        if check(planned:get(preceding.x, preceding.y), p) then
                            russians:remove(russian)
                            break
                        end
                    end
                    if sacChamber ~= nil and step.room.Id == "SacrificialChamber" and check(target, sacChamber) then
                        russians:remove(russian)
                        break
                    end
                end
            end
            if russians:empty() then
                fail(string.format("no more valid Russian tech combinations for %s at (%d, %d)", target.room.Id, target.x, target.y))
            end
            if sacChamber ~= nil and russians:all(function(r) return withSacChamber:contains(r) end) then
                depend(sacChamber, target)
            end
            if russians:all(function(r) return withArchitect:contains(r) end) then
                for _, _, con in planned:connected(architect) do depend(con, target) end
            end
            local stepMap = {}
            local inAll = Set(function()
                local all
                for russian in russians:iter() do
                    local s = Set(function(s)
                        for _, step in ipairs(russian.steps) do
                            local p = planned:get(step.x, step.y)
                            s:add(p)
                            if stepMap[p] == nil then stepMap[p] = { step } else table.insert(stepMap[p], step) end
                        end
                    end)
                    if all == nil then all = s else all = all:intersect(s) end
                end
                return all
            end)
            local toProcess = processed[target] == nil and inAll or inAll:difference(processed[target])
            if not toProcess:empty() then
                processed[target] = inAll
                for step in toProcess:iter() do
                    depend(step, target)
                    changed = true
                    for _, _, adj in planned:adjacent(step) do
                        if adj ~= target and not check(target, adj) then
                            for _, s in ipairs(stepMap[step]) do
                                if Data.WouldConnect(s, adj) then
                                    depend(adj, target)
                                    changed = true
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
        if not changed then break end
    end

    local function getDependency(tile)
        local p = planned:get(tile.x, tile.y)
        if dependencies[p] == nil then return nil end
        for d in dependencies[p]:iter() do
            if not completed:contains(d) then return d end
        end
        return nil
    end

    return getDependency, russianMap
end

function Solver.GetCurrentlyPlacedRussians(grid, plannedTarget, currentSnakes, russianMap)
    local steps = Set(function(steps)
        for russian in russianMap[plannedTarget]:iter() do
            for _, step in ipairs(russian.steps) do
                local s = grid:get(step.x, step.y)
                if base(s.room.Id):contains(step.room.Id) then steps:add(s) end
            end
        end
        local p = grid:get(plannedTarget.x, plannedTarget.y)
        if base(p.room.Id):contains(plannedTarget.room.Id) then steps:add(p) end
    end)
    local placed = grid:flood(grid:entrance(), nil, function(t)
        return currentSnakes:contains(t) or steps:contains(t) or t.room.Id == "Entrance"
    end)
    return steps:intersect(placed)
end

function Solver.GetCurrentSnakesAndRussians(grid, planned, russianMap)
    local snakes = grid:flood(grid:entrance(), nil, function(tile)
        return base(planned:get(tile.x, tile.y).room.Id):contains(tile.room.Id)
    end):without(grid:entrance())
    local russians = Set(function(russians)
        for tile in snakes:iter() do
            for _, _, con in planned:connected(tile) do
                if grid:get(con.x, con.y).room.Id == "Nothing" and russianMap[con] ~= nil then
                    local steps = Set(function(steps)
                        for russian in russianMap[con]:iter() do
                            for _, step in ipairs(russian.steps) do
                                local s = grid:get(step.x, step.y)
                                if base(s.room.Id):contains(step.room.Id) then steps:add(s) end
                            end
                        end
                    end)
                    local placed = grid:flood(grid:entrance(), nil, function(t)
                        return snakes:contains(t) or steps:contains(t) or t.room.Id == "Entrance"
                    end)
                    russians = russians + steps:intersect(placed)
                end
            end
        end
        return russians
    end)
    return snakes, russians
end

function Solver.LockPlanned(grid, planned)
    local _, russianMap = Solver.BuildDependencyGraph(grid, planned)
    local currentSnakes = Solver.GetCurrentSnakesAndRussians(grid, planned, russianMap)
    local russianEnds = Set()
    local russianWeights, priorities, snakeIndices = {}, {}, {}
    for i, s in ipairs(Solver.GetOrderedSnakes(planned)) do
        for j, p in ipairs(s) do
            local g = grid:get(p.x, p.y)
            if currentSnakes:contains(g) then
                priorities[g] = i
                snakeIndices[g] = j
            elseif russianMap[p] == nil then
            else
                local placed = Solver.GetCurrentlyPlacedRussians(grid, p, currentSnakes, russianMap)
                for russian in russianMap[p]:iter() do
                    local steps = { table.unpack(russian.steps) }
                    steps[#steps + 1] = p
                    for ir = #steps, 1, -1 do
                        local step = steps[ir]
                        local r = grid:get(step.x, step.y)
                        if placed:contains(r) and base(step.room.Id):contains(r.room.Id) then
                            russianEnds:add(r)
                            russianWeights[r] = math.max(russianWeights[r] or 0, ir)
                            priorities[r] = math.max(priorities[r] or 0, i)
                            break
                        end
                    end
                end
                break
            end
        end
    end
    local desired = (currentSnakes + russianEnds):without(grid:find(function(t) return t.room.Id == "Architect" end)):without(grid:entrance())
    local locks = {}
    local protected = Set()
    local mode = Solver.cfg.locking_priority or "MostProtection"
    while #locks < 3 do
        local unprotected = desired - protected
        local counts, protecting = {}, {}
        for tile in unprotected:iter() do
            for o in grid:orphaning(tile):intersect(unprotected):iter() do
                counts[o] = (counts[o] or 0) + (russianWeights[o] or 1)
                protecting[o] = (protecting[o] or Set()):with(tile)
            end
        end
        local sortOrder
        if mode == "SnakeOrder" then
            sortOrder = function(a, b)
                local pa, pb = priorities[a] or math.huge, priorities[b] or math.huge
                if pa ~= pb then return pa < pb end
                local ca, cb = counts[a] or 0, counts[b] or 0
                if ca ~= cb then return cb < ca end
                local ia, ib = snakeIndices[a] or math.huge, snakeIndices[b] or math.huge
                return ia < ib
            end
        else
            sortOrder = function(a, b)
                local ca, cb = counts[a] or 0, counts[b] or 0
                if ca ~= cb then return cb < ca end
                local pa, pb = priorities[a] or math.huge, priorities[b] or math.huge
                if pa ~= pb then return pa < pb end
                local ia, ib = snakeIndices[a] or math.huge, snakeIndices[b] or math.huge
                return ia < ib
            end
        end
        local candidates = unprotected:values()
        table.sort(candidates, sortOrder)
        local tile = table.remove(candidates, 1)
        if tile == nil then break end
        locks[#locks + 1] = tile
        if protecting[tile] ~= nil then protected = protected + protecting[tile] end
        protected:add(tile)
    end
    return locks
end

function Solver.UpgradeRooms(grid, planned)
    local upgrades = {}
    grid:flood(grid:entrance(), nil, function(tile)
        local p = planned:get(tile.x, tile.y)
        if base(p.room.Id):contains(tile.room.Id) and tile.tier < tile.room.MaxTier and band(tile.flags, Data.MEDALLION_UPGRADE) == 0
            and tile.room.Id ~= "Architect" and not tile.room.IsRewardRoom and not tile.room.IsPath
            and (tile.room.Id ~= "SacrificialChamber" or not Solver.cfg.dont_level_sac_chamber) then
            local done = true
            for _, _, c in planned:connected(tile) do
                if not base(c.room.Id):contains(grid:get(c.x, c.y).room.Id) then
                    done = false
                    break
                end
            end
            if done then upgrades[#upgrades + 1] = tile end
        end
        return true
    end)
    return upgrades
end

function Solver.FuturePlacements(grid, planned, n)
    local snakes = Solver.GetOrderedSnakes(planned)
    local placed = Set(function(placed)
        for _, _, start in planned:connected(planned:entrance()) do
            placed = placed + planned:flood(start, Set({ planned:entrance() }), function(tile)
                return base(tile.room.Id):contains(grid:get(tile.x, tile.y).room.Id)
            end)
        end
        return placed
    end)
    return Set(function(future)
        local count = 0
        for _, snake in ipairs(snakes) do
            for _, tile in ipairs(snake) do
                if count >= n then return end
                if not placed:contains(tile) then
                    future:add(tile)
                    count += 1
                end
            end
        end
    end)
end

function Solver.PlannedProtection(grid, planned)
    local getDependency, russianMap = Solver.BuildDependencyGraph(grid, planned)
    local snakes, russians = Solver.GetCurrentSnakesAndRussians(grid, planned, russianMap)
    local marginProtection = Solver.MarginProtection(grid, planned, snakes, russians, russianMap)
    return function(now, pos, card, includeMargin)
        local hypothetical = Data.CardAtTile(pos, card)
        if includeMargin and not marginProtection(now, hypothetical) then return false end
        local snakeConnections, entranceConnections = 0, 0
        for _, _, adj in now:adjacent(pos) do
            if Data.WouldConnect(adj, hypothetical) then
                local ag = grid:get(adj.x, adj.y)
                if russians:contains(ag) then return false end
                if snakes:contains(ag) then
                    if getDependency(grid:get(pos.x, pos.y)) ~= nil then return false end
                    if adj.room.ConvertedBy:contains(hypothetical.room.Id) then return false end
                end
                now:flood(adj, nil, function(t)
                    if snakes:contains(grid:get(t.x, t.y)) then
                        snakeConnections += 1
                        return false
                    elseif t.room.Id == "Entrance" then
                        entranceConnections += 1
                        return false
                    end
                    return true
                end)
            end
        end
        if snakeConnections >= 2 or (snakeConnections >= 1 and entranceConnections >= 1) then return false end
        return true
    end
end

function Solver.MarginProtection(grid, planned, snakes, russians, russianMap)
    local avoid = {}
    for tile in Solver.FuturePlacements(grid, planned, 5):iter() do
        avoid[#avoid + 1] = tile
        if russianMap[tile] ~= nil then
            for russian in russianMap[tile]:iter() do
                for _, step in ipairs(russian.steps) do avoid[#avoid + 1] = step end
            end
        end
    end
    local blocking = grid:reachable():without(grid:entrance()):difference(snakes):difference(russians):filter(function(tile)
        for _, a in ipairs(avoid) do
            if (a.x == tile.x and a.y == tile.y) or Data.WouldConnect(a, tile) then return true end
        end
        return false
    end)
    return function(now, hypothetical)
        for _, a in ipairs(avoid) do
            if a.x == hypothetical.x and a.y == hypothetical.y then return false end
            if Data.WouldConnect(a, hypothetical) then return false end
        end
        local hasBlocked, hasBlockedPath, hasOpen, hasOpenPath = false, false, false, false
        for _, _, adj in now:adjacent(hypothetical) do
            if Data.WouldConnect(adj, hypothetical) then
                local requirePaths = adj.room.IsPath or adj.room.Id == "Generator"
                local reachable = false
                now:flood(adj, nil, function(t)
                    if blocking:contains(grid:get(t.x, t.y)) then return false end
                    if t.room.Id == "Entrance" then reachable = true end
                    return not reachable and (not requirePaths or t.room.IsPath)
                end)
                if reachable then
                    hasOpen = true
                    if adj.room.IsPath then hasOpenPath = true end
                elseif requirePaths then
                    hasBlockedPath = true
                else
                    hasBlocked = true
                end
            end
        end
        if (hasBlocked and not hasOpen) or (hasBlockedPath and not hasOpenPath) then return false end
        return true
    end
end

local function TileDistance(a, b)
    return math.abs(a.x - b.x) + math.abs(a.y - b.y)
end

function Solver.PathToArchitect(grid, planned, cards, safe)
    local current = grid:find(function(t) return t.room.Id == "Architect" end)
    if current == nil then return {}, grid end
    local desired = planned:find(function(t) return t.room.Id == "Architect" end)
    if desired == nil then return {}, grid end
    if current.x == desired.x and current.y == desired.y then return {}, grid end
    if grid:connecting(current, grid:entrance()) then return {}, grid end
    local currentDistance = TileDistance(grid:entrance(), current)
    for tile in grid:reachable():iter() do
        local d = TileDistance(tile, current)
        if d < currentDistance then currentDistance = d end
    end
    local maxDistance = cards:size() + currentDistance - 1 - 1
    local candidates = grid:candidates():filter(function(t) return TileDistance(t, current) <= maxDistance end)
    return Solver.PathToArchitectInternal(grid, planned, cards, candidates, current, desired, safe)
end

function Solver.PathToArchitectInternal(grid, planned, cards, candidates, architect, desired, safe)
    local bestActions, bestResult, bestDistance, bestBlocking = {}, grid, math.huge, false
    local sorted = {}
    for c in candidates:iter() do
        if TileDistance(c, desired) > 1 then
            sorted[#sorted + 1] = c
            bestDistance = math.min(bestDistance, TileDistance(c, architect) + 1)
        end
    end
    table.sort(sorted, function(a, b)
        local pa, pb = TileDistance(a, desired) == 1, TileDistance(b, desired) == 1
        if pa ~= pb then return not pa end
        local ca, cb = TileDistance(a, architect) == 1, TileDistance(b, architect) == 1
        if ca ~= cb then return ca end
        local da = math.min(2, math.abs(a.x - desired.x)) + math.min(2, math.abs(a.y - desired.y))
        local db = math.min(2, math.abs(b.x - desired.x)) + math.min(2, math.abs(b.y - desired.y))
        if da ~= db then return db < da end
        return TileDistance(a, architect) < TileDistance(b, architect)
    end)
    for _, candidate in ipairs(sorted) do
        for card in cards:iter() do
            if grid:placeable(candidate, card) and safe(grid, candidate, card, false) then
                local placed = grid:place(candidate, card)
                if TileDistance(candidate, architect) == 1 then
                    return { Data.Placement(candidate, card, "PathToArchitect") }, placed
                end
                local actions, result = {}, placed
                local remaining = cards:without(card)
                if not remaining:empty() then
                    local nextCandidates = Set(function(set)
                        for _, _, adj in placed:adjacent(candidate) do
                            if TileDistance(adj, architect) < TileDistance(candidate, architect) and adj.room.Id == "Nothing" then set:add(adj) end
                        end
                    end)
                    actions, result = Solver.PathToArchitectInternal(placed, planned, remaining, nextCandidates, architect, desired, safe)
                end
                table.insert(actions, 1, Data.Placement(candidate, card, "PathToArchitect"))
                local blocking = false
                for _, pl in ipairs(actions) do
                    if TileDistance(pl, desired) == 1 then
                        blocking = true
                        break
                    end
                end
                if TileDistance(candidate, architect) - #actions == 0 and not blocking then return actions, result end
                local distance = math.huge
                for _, pl in ipairs(actions) do distance = math.min(distance, TileDistance(pl, desired)) end
                if distance < bestDistance or (distance == bestDistance and not blocking and bestBlocking)
                    or (distance == bestDistance and blocking == bestBlocking and #actions < #bestActions) then
                    bestActions, bestResult, bestDistance, bestBlocking = actions, result, distance, blocking
                end
            end
        end
    end
    return bestActions, bestResult
end

local CenterPath = { { x = 1, y = 4 }, { x = 2, y = 4 }, { x = 3, y = 4 }, { x = 4, y = 4 }, { x = 5, y = 4 } }

function Solver.FillCenterWithTrash(grid, planned, cards, radius, safe)
    local actions = {}
    local margin = Solver.cfg.center_trash_margin ~= false
    local columnCards = Set(function(set)
        for card in cards:iter() do
            if card.room.IsPath and band(card.flags, Data.E) ~= 0 and band(card.flags, Data.W) ~= 0 then set:add(card) end
        end
    end)
    for _, coords in ipairs(CenterPath) do
        if not Solver.WouldPreventArchitectSpawn(grid, planned, coords) then
            for card in columnCards:iter() do
                if grid:placeable(coords, card) and safe(grid, coords, card, margin) then
                    actions[#actions + 1] = Data.Placement(coords, card, "FillCenterWithTrash")
                    grid = grid:place(coords, card)
                    columnCards = columnCards:without(card)
                    cards = cards:without(card)
                    break
                end
            end
        end
    end
    if Solver.cfg.center_trash_only_non_path then
        cards = cards:filter(function(card) return not card.room.IsPath end)
    end
    local cx, cy = (Data.GRID_WIDTH - 1) / 2, (Data.GRID_HEIGHT - 1) / 2
    local function fill()
        local raw = grid:candidates()
        local candidates = raw:filter(function(tile)
            if Solver.WouldPreventArchitectSpawn(grid, planned, tile) then return false end
            for _, _, adj in grid:adjacent(tile) do
                if adj.room.Id == "Architect" then return false end
            end
            return 1 + math.max(math.abs(tile.y - cy), math.abs(tile.x - cx)) <= radius
        end):values()
        local blocks = {}
        if Solver.cfg.architect_moving then
            local p = planned:find(function(t) return t.room.Id == "Architect" end)
            local a = grid:find(function(t) return t.room.Id == "Architect" end)
            if p ~= nil and a ~= nil and (p.x ~= a.x or p.y ~= a.y) then
                for _, candidate in ipairs(candidates) do
                    for _, _, adj in grid:adjacent(candidate) do
                        if adj.room.Id == "Nothing" and not raw:contains(adj) then blocks[candidate] = (blocks[candidate] or 0) + 1 end
                    end
                end
            end
        end
        table.sort(candidates, function(a, b)
            local ba, bb = blocks[a] or 0, blocks[b] or 0
            if ba ~= bb then return bb < ba end
            local da = math.abs(a.y - cy) + math.abs(a.x - cx)
            local db = math.abs(b.y - cy) + math.abs(b.x - cx)
            return da < db
        end)
        for _, candidate in ipairs(candidates) do
            for card in cards:iter() do
                if grid:placeable(candidate, card) and safe(grid, candidate, card, margin) then
                    actions[#actions + 1] = Data.Placement(candidate, card, "FillCenterWithTrash")
                    grid = grid:place(candidate, card)
                    cards = cards:without(card)
                    return true
                end
            end
        end
        return false
    end
    while not cards:empty() and fill() do end
    return actions, grid
end

function Solver.SolveUnplanned(grid, cards, medallions)
    local actions = {}
    cards = cards:filter(function(card) return not card.room.IsPath end)
    local function fill()
        for candidate in grid:candidates():iter() do
            for card in cards:iter() do
                if grid:placeable(candidate, card) then
                    actions[#actions + 1] = Data.Placement(candidate, card, "SolveUnplanned")
                    grid = grid:place(candidate, card)
                    cards = cards:without(card)
                    return true
                end
            end
        end
        return false
    end
    while not cards:empty() and fill() do end
    return actions, grid
end

function Solver.ValidatePlan(cfg, planned, grid, notify)
    if cfg.unplanned then
        return notify(false, "Unplanned mode is on: the Temple plan is not used.")
    end
    if planned == nil then
        return notify(true, "No Temple plan: paste a plan URL from " .. "https://sulozor.github.io/" .. " or turn on Unplanned.")
    end
    local loaded = grid ~= nil and grid:entrance().room.Id == "Entrance"
    if grid ~= nil and not loaded then
        notify(false, "The Temple grid has not been loaded by the game yet.")
    end
    local p = planned:find(function(t) return t.room.Id == "Architect" end)
    if p == nil then notify(true, "Your plan does not contain an Architect.") end
    if loaded then
        local c = grid:find(function(t) return t.room.Id == "Architect" end)
        if c == nil then notify(true, "No Architect found on the current Temple grid.") end
        if p ~= nil and c ~= nil and (c.x ~= p.x or c.y ~= p.y) then
            if cfg.architect_moving then
                notify(false, "The Architect is not in the planned position. Architect Moving is on: the bot rushes the Architect to move it.")
            else
                notify(true, "The Architect is not in the planned position. Adjust your plan, run Unplanned or turn on Architect Moving.")
            end
        end
    end
end

return Solver
