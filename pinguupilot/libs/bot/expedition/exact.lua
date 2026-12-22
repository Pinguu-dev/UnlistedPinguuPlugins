local X = {}

X.MAX_CELLS = 2500
X.PER_SET = 3
X.TRANSIT_STEP = 45

local function round(v)
    return math.floor(v + 0.5)
end

local function d2(a, b)
    return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2
end

local function graph(targets, params, incumbent)
    local r2 = params.explosionRange ^ 2
    local gap = params.spacing or 20
    local cells, index, by_set = {}, {}, {}
    local function add(x, y, keep)
        x, y = round(x), round(y)
        local key = x .. "," .. y
        if index[key] then return index[key] end
        local cell = { x = x, y = y, set = {} }
        for _, p in ipairs(params.placed or {}) do
            if d2(p, cell) < gap * gap then return nil end
        end
        for i, t in ipairs(targets) do
            if d2(t, cell) <= r2 then cell.set[#cell.set + 1] = i end
        end
        if not keep then
            local name = table.concat(cell.set, ",")
            local group = by_set[name]
            if not group then
                group = {}
                by_set[name] = group
            end
            if name ~= "" then
                if #group >= X.PER_SET then return nil end
                for _, o in ipairs(group) do
                    if d2(o, cell) < 144 then return nil end
                end
            end
            group[#group + 1] = cell
        end
        if #cells >= 8192 then return nil end
        cells[#cells + 1] = cell
        index[key] = #cells
        return #cells
    end
    local chain = {}
    for _, p in ipairs(incumbent) do
        local i = add(p.x, p.y, true)
        if not i then
            chain = nil
            break
        end
        chain[#chain + 1] = i
    end
    local x0, y0, x1, y1 = params.origin.x, params.origin.y, params.origin.x, params.origin.y
    for _, t in ipairs(targets) do
        add(t.x, t.y)
        x0, y0, x1, y1 = math.min(x0, t.x), math.min(y0, t.y), math.max(x1, t.x), math.max(y1, t.y)
    end
    for i, a in ipairs(targets) do
        for k = i + 1, #targets do
            local b = targets[k]
            if #cells < X.MAX_CELLS and d2(a, b) <= 4 * r2 then add((a.x + b.x) / 2, (a.y + b.y) / 2) end
        end
    end
    local step = math.max(8, params.explosionRange / 3)
    for _, t in ipairs(targets) do
        local n = math.floor(params.explosionRange / step)
        for i = -n, n do
            for k = -n, n do
                if #cells < X.MAX_CELLS and (i * i + k * k) * step * step <= r2 then add(t.x + i * step, t.y + k * step) end
            end
        end
    end
    for x = x0, x1, X.TRANSIT_STEP do
        for y = y0, y1, X.TRANSIT_STEP do
            if #cells < X.MAX_CELLS + 600 then add(x, y) end
        end
    end
    return cells, chain
end

function X.start(plan, params, worth, check_cells)
    local make = core.league.expedition.solve_exact
    if type(make) ~= "function" then return nil, "unavailable" end
    local budget = math.min(32, params.explosivesLeft or 0)
    local r2 = params.explosionRange ^ 2
    local targets, values = {}, {}
    for _, t in ipairs(params.targets) do
        local v = worth(t, #(params.placed or {}) + budget)
        local fresh = v > 0
        for _, p in ipairs(params.placed or {}) do fresh = fresh and d2(p, t) > r2 end
        if fresh then targets[#targets + 1] = { x = t.x, y = t.y, v = v } end
    end
    table.sort(targets, function(a, b) return a.v > b.v end)
    while #targets > 128 do targets[#targets] = nil end
    if #targets == 0 or budget == 0 then return nil, "nothing to improve" end
    for i, t in ipairs(targets) do values[i] = t.v end
    local cells, chain = graph(targets, params, plan.placements)
    local head = { x = round(params.origin.x), y = round(params.origin.y) }
    local reach = params.placementRange
    local memo = {}
    local domain = true
    local function links(from)
        local a = from == 0 and head or cells[from]
        local ids, list, out = {}, {}, {}
        for i, c in ipairs(cells) do
            if i ~= from and d2(a, c) <= (reach + 10) ^ 2 then
                ids[#ids + 1] = i
                list[#list + 1] = { x = c.x, y = c.y }
            end
        end
        if #list > 0 then
            for k, v in ipairs(check_cells(list, a) or {}) do
                local c = list[k]
                out[ids[k]] = v.ok == true and v.lands ~= false and (not v.landing or (v.landing.x == c.x and v.landing.y == c.y))
                if v.proof_domain == false then domain = false end
            end
        end
        return out
    end
    local function check(from, to)
        local row = memo[from]
        if not row then
            row = links(from)
            memo[from] = row
        end
        return row[to] == true
    end
    memo[0] = links(0)
    local function open(seed)
        local ok, proof, why = pcall(make, {
            head = head, cells = cells, reach = reach, spacing = params.spacing or 20, budget = budget,
            values = values, incumbent = seed, check = check, proof_domain = domain,
        })
        if not ok then return nil, tostring(proof) end
        return proof, why
    end
    if not chain then return nil, "the solved route breaks the spacing" end
    local proof, why = open(chain)
    if not proof then return nil, tostring(why) end
    return { proof = proof, cells = cells, count = #cells, targets = #targets, used = 0 }
end

function X.step(job, ms)
    local at = os.clock()
    local ok, r = pcall(job.proof.step, job.proof, ms)
    job.used = job.used + (os.clock() - at) * 1000
    if not ok or type(r) ~= "table" then return nil, tostring(r) end
    job.last = r
    return r
end

function X.best(job)
    local r = job.last
    if not r then return nil end
    local out = {}
    for _, i in ipairs(r.chain or {}) do out[#out + 1] = { x = job.cells[i].x, y = job.cells[i].y } end
    return { cells = out, value = r.value }
end

return X
