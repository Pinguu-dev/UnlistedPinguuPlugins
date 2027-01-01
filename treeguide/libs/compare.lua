local Graph = require("graph")

local Compare = {}
local THIRD = 3

local function fits(from, to)
    return from == 0 or from == to
end

local function sorted(set)
    local out = {}
    for id in pairs(set) do out[#out + 1] = id end
    table.sort(out)
    return out
end

local function reach(seeds, set)
    local seen, queue, head = {}, {}, 1
    for _, id in ipairs(seeds) do
        seen[id] = 0
        queue[#queue + 1] = id
    end
    while queue[head] do
        local id = queue[head]
        head += 1
        local tag = set[id] or 0
        for other in pairs(Graph.near[id]) do
            if set[other] and not seen[other] and fits(tag, set[other]) then
                seen[other] = seen[id] + 1
                queue[#queue + 1] = other
            end
        end
    end
    return seen
end

local function rank(n)
    return n.keystone and 3 or n.notable and 2 or n.jewel and 1 or 0
end

local function head_of(ids)
    local best = ids[#ids]
    for _, id in ipairs(ids) do
        if rank(Graph.node[id]) > rank(Graph.node[best]) then best = id end
    end
    return best
end

local function next_way(have, missing, goal, only_big)
    local cost, before, done = {}, {}, {}
    local near, far = {}, {}
    for id in pairs(have) do
        cost[id] = 0
        near[#near + 1] = id
    end
    table.sort(near)
    local best, price = nil, math.huge
    while #near > 0 do
        for _, id in ipairs(near) do
            if not done[id] then
                done[id] = true
                if missing[id] and (not only_big or Graph.node[id].big) then
                    local r = rank(Graph.node[id])
                    if not best or cost[id] < price or cost[id] == price and (r > rank(Graph.node[best]) or r == rank(Graph.node[best]) and id < best) then best, price = id, cost[id] end
                end
                for other in pairs(Graph.near[id]) do
                    if missing[other] and not cost[other] and (Graph.node[id].start or fits(goal[id], goal[other])) then
                        cost[other], before[other] = cost[id] + 1, id
                        far[#far + 1] = other
                    end
                end
            end
        end
        if best then break end
        table.sort(far)
        near, far = far, {}
    end
    if not best then return nil end
    local way, id = {}, best
    while id and missing[id] do
        table.insert(way, 1, id)
        id = before[id]
    end
    return way
end

local function parts_of(set, order)
    local out, seen = {}, {}
    for _, id in ipairs(order) do
        if not seen[id] then
            local part, stack = {}, { id }
            seen[id] = true
            while #stack > 0 do
                local at = table.remove(stack)
                part[#part + 1] = at
                for other in pairs(Graph.near[at]) do
                    if set[other] and not seen[other] then
                        seen[other] = true
                        stack[#stack + 1] = other
                    end
                end
            end
            out[#out + 1] = part
        end
    end
    return out
end

local function spent(set)
    local sum = { [0] = 0, 0, 0, 0 }
    for id, tag in pairs(set) do
        local n = Graph.node[id]
        if not n.asc and not n.free then sum[tag] = (sum[tag] or 0) + 1 end
    end
    return sum[0] + math.max(sum[1], sum[2], sum[3])
end

local function keep_bridges(R, seeds, goal, mine)
    local solid = {}
    for id, tag in pairs(mine) do
        if goal[id] or R.kept[id] then solid[id] = tag end
    end
    local linked, all = reach(seeds, solid), reach(seeds, mine)
    for _, id in ipairs(sorted(R.kept)) do
        local at = id
        while not linked[at] and all[at] and all[at] > 0 do
            linked[at] = all[at]
            if not goal[at] and not R.kept[at] then
                R.kept[at] = true
                R.kept_count += 1
            end
            local back, solid_back = nil, nil
            for other in pairs(Graph.near[at]) do
                if all[other] and all[other] < all[at] and fits(mine[other] or 0, mine[at]) then
                    back = back or other
                    if linked[other] then solid_back = other end
                end
            end
            at = solid_back or back
            if not at then break end
        end
    end
end

function Compare.run(goal_in, mine_in, rest)
    local R = { steps = {}, place = {}, groups = {}, wrong = {}, status = {}, back = {}, fixes = {}, loose = {}, total = 0, right = 0, free_now = 0, kept = {}, kept_count = 0 }
    local class_start, mine_start = Graph.start[goal_in.class], Graph.start[mine_in.class]
    R.class_ok = class_start ~= nil and class_start == mine_start
    R.asc_ok = goal_in.asc == nil or mine_in.asc == nil or goal_in.asc == mine_in.asc
    local asc = mine_in.asc or goal_in.asc
    R.goal_asc, R.mine_asc = goal_in.asc, mine_in.asc

    local goal, mine = {}, {}
    local told, used = false, false
    for _, tag in pairs(goal_in.set) do told = told or tag == THIRD end
    for _, tag in pairs(mine_in.set) do used = used or tag == THIRD end
    local quiet = used and not told
    for id, tag in pairs(goal_in.set) do
        local n = Graph.node[id]
        if tag < 0 then tag = mine_in.set[id] or 0 end
        if n.free then
            if n.asc and R.asc_ok and mine_in.set[id] == nil then R.fixes[#R.fixes + 1] = { id = id, kind = "choice", tag = tag } end
        elseif not n.asc or R.asc_ok then goal[id] = tag end
    end
    for id, tag in pairs(mine_in.set) do
        local n = Graph.node[id]
        if not n.free and (not n.asc or R.asc_ok) then
            mine[id] = tag
            if quiet and tag == THIRD and not goal[id] then
                R.kept[id] = true
                R.kept_count += 1
            end
        end
    end
    R.goal, R.mine = goal, mine
    R.goal_cost, R.mine_cost = spent(goal), spent(mine)
    if not R.class_ok then return R end

    local seeds = { class_start }
    if asc and Graph.asc_start[asc] then seeds[2] = Graph.asc_start[asc] end
    R.seeds = seeds

    local linked = reach(seeds, goal)
    local have, missing, left = {}, {}, 0
    for _, id in ipairs(seeds) do have[id] = true end
    for id, tag in pairs(goal) do
        if mine[id] then
            R.right += 1
            R.total += 1
            have[id] = true
            if mine[id] ~= tag and not (quiet and (mine[id] == THIRD or Graph.node[id].attribute and tag == 0)) then R.fixes[#R.fixes + 1] = { id = id, kind = "set", tag = tag, was = mine[id] } end
            local want, got = goal_in.attr[id], mine_in.attr[id]
            if want and got and want ~= got then R.fixes[#R.fixes + 1] = { id = id, kind = "attribute", want = want, was = got } end
        elseif linked[id] then
            R.total += 1
            missing[id] = true
            left += 1
        else
            R.loose[#R.loose + 1] = id
        end
    end
    table.sort(R.loose)
    table.sort(R.fixes, function(a, b) return a.id < b.id end)
    for _, id in ipairs(seeds) do goal[id] = 0 end
    rest()

    while left > 0 do
        local way = next_way(have, missing, goal, true)
        local small = way == nil
        way = way or next_way(have, missing, goal, false)
        if not way then
            for _, id in ipairs(sorted(missing)) do R.loose[#R.loose + 1] = id end
            break
        end
        local last = R.groups[#R.groups]
        local group = small and last and last.small and #last.ids < 12 and last or nil
        if not group then
            group = { ids = {}, small = small }
            R.groups[#R.groups + 1] = group
        end
        for _, id in ipairs(way) do
            missing[id], have[id] = nil, true
            left -= 1
            R.steps[#R.steps + 1] = id
            R.place[id], R.status[id] = #R.steps, "missing"
            group.ids[#group.ids + 1] = id
        end
        group.id, group.first = head_of(group.ids), R.place[group.ids[1]]
        rest()
    end

    if R.kept_count > 0 then keep_bridges(R, seeds, goal, mine) end
    local wrong, count = {}, 0
    for id in pairs(mine) do
        if not goal[id] and not R.kept[id] then
            wrong[id] = true
            count += 1
            R.status[id] = "later"
        end
    end
    if count > 0 then
        local now = table.clone(mine)
        local base = reach(seeds, now)
        local order = sorted(wrong)
        table.sort(order, function(a, b)
            local da, db = base[a] or 9999, base[b] or 9999
            if da ~= db then return da > db end
            return a < b
        end)
        local moved = true
        while moved do
            moved = false
            for _, id in ipairs(order) do
                if R.status[id] == "later" then
                    local tag = now[id]
                    now[id] = nil
                    local after, ok = reach(seeds, now), true
                    for other in pairs(now) do
                        if base[other] and not after[other] then ok = false break end
                    end
                    if ok then
                        R.status[id], moved = "now", true
                        R.wrong[#R.wrong + 1] = id
                    else
                        now[id] = tag
                    end
                    rest()
                end
            end
        end
        R.free_now = #R.wrong
        for _, id in ipairs(order) do
            if R.status[id] == "later" then R.wrong[#R.wrong + 1] = id end
        end
        for _, ids in ipairs(parts_of(wrong, R.wrong)) do
            local open = 0
            for _, id in ipairs(ids) do
                if R.status[id] == "now" then open += 1 end
            end
            R.back[#R.back + 1] = { ids = ids, id = head_of(ids), open = open }
        end
    end
    for _, f in ipairs(R.fixes) do
        if not R.status[f.id] then R.status[f.id] = "fix" end
    end

    R.lines = {}
    local drawn = {}
    for _, id in ipairs(R.steps) do
        for other, edge in pairs(Graph.near[id]) do
            if goal[other] and not drawn[edge] and (fits(goal[id], goal[other]) or fits(goal[other], goal[id])) then
                drawn[edge] = true
                R.lines[#R.lines + 1] = { edge = edge, place = math.max(R.place[id], R.place[other] or 0) }
            end
        end
    end
    for _, id in ipairs(seeds) do goal[id] = nil end
    return R
end

return Compare
