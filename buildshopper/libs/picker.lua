local Needs = require("needs")

local Picker = {}

Picker.MODES = {
    { id = "cheap", label = "Cheapest", hint = "Good enough, low price", pay = 0.1 },
    { id = "balanced", label = "Balanced", hint = "Best for the money", pay = 0.035 },
    { id = "best", label = "Best", hint = "As close as possible", pay = 0.006 },
}
local SHORT = { fire = 0.04, cold = 0.04, lightning = 0.04, chaos = 0.012, str = 0.02, dex = 0.02, int = 0.02 }
local OPEN = { fire = 0.35, cold = 0.35, lightning = 0.35, chaos = 0.06, str = 0.3, dex = 0.3, int = 0.3 }
local KICKS, SEED = 300, 7919
local EMPTY, SPARE = 10, 5
local WHOLE = 4
local ROUNDS = 12

local function dice(seed)
    return function(n)
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed // 65536 % n + 1
    end
end

local function doubling(chaos, unit)
    return math.log(1 + chaos / unit, 2)
end

function Picker.solve(slots, aim, pay, pins, unit)
    local n = #slots
    local picks, used, sum, have = table.create(n, false), {}, 0, table.clone(aim.start)
    local typical = unit
    for _, s in ipairs(slots) do
        local low = math.huge
        for _, c in ipairs(s.cands) do
            if c.alike >= 0.6 then low = math.min(low, c.chaos) end
        end
        if low < math.huge then typical += low end
    end
    local function worth(c)
        return (c.spare and SPARE or 0) + 1 - c.alike + pay * (doubling(c.chaos, unit) + WHOLE * c.chaos / typical)
    end
    local cost = {}
    for i, s in ipairs(slots) do
        cost[i] = {}
        for j, c in ipairs(s.cands) do cost[i][j] = worth(c) end
    end
    local tight = {}
    for _, a in ipairs(Needs.ATTR) do
        local most, least = 0, aim.start[a]
        for _, s in ipairs(slots) do
            local low = math.huge
            for _, c in ipairs(s.cands) do
                if c.need[a] > s.need[a] then most = math.max(most, c.need[a]) end
                low = math.min(low, c.gain[a])
            end
            if s.searched then least += s.times * (math.min(low, 0) - s.gain[a]) end
        end
        if most > least then tight[#tight + 1] = a end
    end
    local function pain(h)
        local p = 0
        for _, e in ipairs(Needs.RES) do
            local short = aim.goal[e] - h[e]
            if short > 0 then p += OPEN[e] + short * SHORT[e] end
        end
        for _, a in ipairs(tight) do
            local short = 0
            for i, s in ipairs(slots) do
                local c = picks[i] and s.cands[picks[i]]
                if c then short = math.max(short, math.min(c.need[a], 1e5) - math.max(h[a], s.need[a])) end
            end
            if short > 0 then p += OPEN[a] + short * SHORT[a] end
        end
        return p
    end
    local function shift(i, j, way)
        local s = slots[i]
        local c = j and s.cands[j]
        for _, e in ipairs(Needs.ALL) do have[e] += way * s.times * ((c and c.gain[e] or 0) - s.gain[e]) end
        sum += way * (c and cost[i][j] or EMPTY)
        if c then used[c.id] = way > 0 and i or nil end
    end
    local free = {}
    for i, s in ipairs(slots) do
        if s.searched then
            local pin = nil
            for j, c in ipairs(s.cands) do
                if pins[s.key] == c.id then pin = j end
            end
            if pin and not used[s.cands[pin].id] then
                picks[i] = pin
            else
                free[#free + 1] = i
            end
            shift(i, picks[i], 1)
        end
    end
    local function try(i, j)
        local old = picks[i]
        shift(i, old, -1)
        picks[i] = j
        shift(i, j, 1)
        return old
    end
    local now = sum + pain(have)
    local function descend()
        for _ = 1, ROUNDS do
            local moved = false
            for _, i in ipairs(free) do
                local best, best_j = now, nil
                local mine = picks[i]
                for j, c in ipairs(slots[i].cands) do
                    if j ~= mine and not used[c.id] then
                        try(i, j)
                        local v = sum + pain(have)
                        if v < best - 1e-9 then best, best_j = v, j end
                        try(i, mine)
                    end
                end
                if best_j then
                    try(i, best_j)
                    now, moved = best, true
                end
            end
            if not moved then return end
        end
    end
    descend()
    local function result()
        local chosen = {}
        for i, s in ipairs(slots) do
            local j = picks[i]
            chosen[s.key] = j and s.cands[j] or nil
        end
        return chosen, table.clone(have)
    end
    local able = {}
    for _, i in ipairs(free) do
        if #slots[i].cands > 1 then able[#able + 1] = i end
    end
    local random, left = dice(SEED), #able > 1 and KICKS or 0
    local function kick()
        if left <= 0 then return false end
        left -= 1
        local before, value = table.clone(picks), now
        for _ = 1, 2 + random(3) do
            local i = able[random(#able)]
            local j = random(#slots[i].cands)
            if not used[slots[i].cands[j].id] then try(i, j) end
        end
        now = sum + pain(have)
        descend()
        if now < value - 1e-6 then return true, true end
        for _, i in ipairs(able) do try(i, nil) end
        for _, i in ipairs(able) do try(i, before[i]) end
        now = value
        return true, false
    end
    return { worth = worth, result = result, kick = kick }
end

return Picker
