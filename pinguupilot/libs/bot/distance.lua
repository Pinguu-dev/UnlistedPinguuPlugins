local D = { MOST = 60 }

local HOLD = 0.7
local STEP, CLOSEST = 0.65, 8
local FIRST_MS, NEXT_MS = 2500, 1500
local GONE_MS, PAUSE_MS = 2000, 300
local UNDER_FIRE = 0.1
local MAIN_PART = 0.5

local s = nil

function D.common(list)
    local most = 0
    for _, r in ipairs(list) do most = math.max(most, r) end
    local out = most
    for _, r in ipairs(list) do
        if r >= most * MAIN_PART then out = math.min(out, r) end
    end
    return out
end

function D.base(skills, fixed, most)
    if fixed > 0 then return math.min(skills, fixed / 0.8) end
    return math.min(skills, math.max(CLOSEST, most) / HOLD)
end

function D.reach(skills, fixed, most)
    local base = D.base(skills, fixed, most)
    return math.min(base, math.max(base * (s and s.part or 1), CLOSEST / HOLD))
end

function D.closer()
    return s ~= nil and s.part < 1
end

function D.reset()
    s = nil
end

local function life(e)
    local ok, hp = pcall(e.get_health, e)
    return ok and tonumber(hp) or nil
end

local function hurtable(e)
    local ok, can = pcall(function() return e:is_targetable() ~= false and e:cannot_be_damaged() ~= true end)
    return not ok or can
end

function D.watch(now, pos, id, reach, lost)
    if not id then
        if s and now - s.seen > GONE_MS then s = nil end
        return
    end
    local e = core.object_manager.get_entity(id)
    local p = e and e:get_position()
    if not p then return end
    local hp = life(e)
    if not s or s.id ~= id then s = { id = id, hp = hp, at = now, part = 1 } end
    if now - (s.seen or now) > PAUSE_MS then s.at = now end
    s.seen = now
    local d = math.sqrt((p.x - pos.x) ^ 2 + (p.y - pos.y) ^ 2)
    if not hp or not s.hp or hp < s.hp or d > reach or lost >= UNDER_FIRE or not hurtable(e) then s.at = now end
    s.hp = hp
    if now - s.at < (s.part == 1 and FIRST_MS or NEXT_MS) or reach * HOLD <= CLOSEST then return end
    s.part, s.at = s.part * STEP, now
    core.log(string.format("Bot: no damage from %.0f cells, going closer", d))
end

return D
