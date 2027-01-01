local Dash = {}

local MIN_SHARE = 0.4

Dash.ENEMY_NEAR = 15

function Dash.spot(origin, dest, range, clear, path, near)
    local distance = origin:getDistanceXY(dest)
    local least = near or range * MIN_SHARE
    if range <= 0 or distance < least then return nil end
    local straight = origin:towards(dest, math.min(range, distance))
    if clear(origin, straight) then return straight end
    local locations = path()
    for i = #locations, 1, -1 do
        local loc = locations[i]
        local step = origin:getDistanceXY(loc)
        if step >= least and step <= range and clear(origin, loc) then return loc end
    end
    return nil
end

function Dash.along(origin, points, range, clear)
    if range <= 0 then return nil end
    for i = #points, 1, -1 do
        local step = origin:getDistanceXY(points[i])
        if step >= range * MIN_SHARE and step <= range and clear(origin, points[i]) then return points[i] end
    end
    return nil
end

local LEAD = { shroud = 200, dodge_roll = 600 }

function Dash.can_follow(action, ran_ms)
    local lead = LEAD[action]
    return lead ~= nil and ran_ms >= lead
end

return Dash
