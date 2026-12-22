local S = {}

S.EXTRA_WEIGHT = 0.05
S.UNPRICED_RUNE = 3
S.BUDGET_MS = 5000
S.MAX_TARGETS = 128

local function round(v)
    return math.floor(v + 0.5)
end

local function worth(t, max)
    if t.kind == "runeRemnant" then return math.max(tonumber(t.ex) or 0, S.UNPRICED_RUNE) end
    local v = t.value
    if type(v) == "function" then v = v(0, max) end
    return (tonumber(v) or 0) * S.EXTRA_WEIGHT
end

S.worth = worth

function S.start(params)
    if type(core.league.expedition.solve) ~= "function" then return nil, "unavailable" end
    if #(params.forbiddenTargetIndices or {}) > 0 then return nil, "forbidden relics" end
    local placed = {}
    for i, p in ipairs(params.placed or {}) do placed[i] = { x = round(p.x), y = round(p.y) } end
    local budget = math.min(32, params.explosivesLeft or 0)
    local list = {}
    for i, t in ipairs(params.targets or {}) do
        local v = worth(t, #placed + budget)
        if v > 0 then
            list[#list + 1] = { x = round(t.x), y = round(t.y), id = i, kind = t.kind == "runeRemnant" and "rune" or "marker", value = v, extent = t.size or 0 }
        end
    end
    if #list == 0 then return nil, "no targets" end
    table.sort(list, function(a, b) return a.value > b.value end)
    while #list > S.MAX_TARGETS do list[#list] = nil end
    local head = { x = round(params.origin.x), y = round(params.origin.y) }
    local ok, job, why = pcall(core.league.expedition.solve, {
        head = head, detonator = params.detonator and { x = round(params.detonator.x), y = round(params.detonator.y) } or nil, placed = placed,
        budget = budget, radius = params.explosionRange, reach = params.placementRange, spacing = params.spacing or 20, targets = list,
    }, { threads = 4, exact_ms = S.BUDGET_MS })
    if not ok then return nil, tostring(job) end
    if not job then return nil, tostring(why) end
    return job
end

function S.plan(best, params)
    local placements, covered = {}, {}
    for _, p in ipairs(params.placed or {}) do
        for i, t in ipairs(params.targets) do
            if (p.x - t.x) ^ 2 + (p.y - t.y) ^ 2 <= (params.explosionRange + (t.size or 0)) ^ 2 then covered[i] = true end
        end
    end
    local runes = 0
    for _, c in ipairs(best.cells or {}) do
        local ids = {}
        for i, t in ipairs(params.targets) do
            if not covered[i] and (c.x - t.x) ^ 2 + (c.y - t.y) ^ 2 <= (params.explosionRange + (t.size or 0)) ^ 2 then
                covered[i] = true
                if t.kind == "runeRemnant" then runes = runes + 1 end
                if t.id ~= nil then ids[#ids + 1] = t.id end
            end
        end
        placements[#placements + 1] = { x = c.x, y = c.y, coveredTargetIds = ids }
    end
    return { placements = placements, totalValue = best.value or 0, targets = params.targets, algorithm = "solve", runes = runes }
end

return S
