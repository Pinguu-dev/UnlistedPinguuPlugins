local Snap = {}

-- Live entity flags, not apparent Life or cached threat membership.
function Snap.attackable(e)
    if not e then return false end
    local ok, alive, hostile, targetable, immune = pcall(function()
        return e:is_alive(), e:is_hostile(), e:is_targetable(), e:cannot_be_damaged()
    end)
    return ok and alive == true and hostile == true and targetable == true and immune ~= true
end

function Snap.attackable_row(r)
    return r ~= nil and r.targetable ~= false
        and (r.health_percent == nil or r.health_percent > 0)
        and Snap.attackable(r.entity)
end

local rows, rows_range, rows_limit = nil, 0, 0
local keyed = {}
local skills = nil
local want_range, want_limit = 0, 0
local next_range, next_limit = 0, 0

function Snap.begin()
    rows, rows_range, rows_limit = nil, 0, 0
    keyed = {}
    skills = nil
    want_range, want_limit = next_range, next_limit
    next_range, next_limit = 0, 0
end

local function derive(range, limit)
    if not rows then return nil end
    local full = #rows < rows_limit
    local out = {}
    for _, r in ipairs(rows) do
        if r.distance > range then return out end
        out[#out + 1] = r
        if #out >= limit then return out end
    end
    if full and rows_range >= range then return out end
    return nil
end

function Snap.threats(opts)
    local range, limit = opts.range or 80, opts.limit
    if not limit then return core.combat.get_threats(opts) end
    if opts.min_rarity then
        local key = opts.min_rarity .. ":" .. range .. ":" .. limit
        if not keyed[key] then
            local list, why = core.combat.get_threats(opts)
            if not list then return nil, why end
            keyed[key] = list
        end
        return keyed[key]
    end
    next_range, next_limit = math.max(next_range, range), math.max(next_limit, limit)
    local out = derive(range, limit)
    if out then return out end
    local r, l = math.max(range, want_range, rows_range), math.max(limit, want_limit, rows_limit)
    local list, why = core.combat.get_threats({ range = r, limit = l })
    if not list then return nil, why end
    rows, rows_range, rows_limit = list, r, l
    return derive(range, limit) or core.combat.get_threats(opts)
end

function Snap.skills()
    if not skills then
        local list, why = core.skill_book.get_skills()
        if not list then return nil, why end
        skills = list
    end
    return skills
end

return Snap
