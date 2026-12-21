local Poe = require("poe")

local Travel = {}

Travel.MAX_WAYPOINT_DISTANCE = 100
Travel.MAX_OBSTRUCTION_DISTANCE = 5

function Travel.isObstructed(location)
    local me = Poe.getLocalPlayer()
    if not me then return true end
    local pLoc = me:getLocation()
    if not me:hasLineOfSightTo(location, false) then return true end
    local short = pLoc:towards(location, math.min(Travel.MAX_OBSTRUCTION_DISTANCE, pLoc:getDistanceXY(location)))
    if not me:hasLineOfSightTo(short, false) then return true end
    return false
end

function Travel.getNextLocation(destination, locations, extend)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local pLoc = me:getLocation()
    locations = locations or { destination }
    if not Travel.isObstructed(destination) then
        if extend then return pLoc:towards(destination, Travel.MAX_WAYPOINT_DISTANCE) end
        return destination
    end
    for i = #locations, 1, -1 do
        local wp = locations[i]
        local d = wp:getDistanceXY(pLoc)
        if d >= 1 and d <= Travel.MAX_WAYPOINT_DISTANCE and not Travel.isObstructed(wp) then return wp end
    end
    local first = locations[1]
    if first and first:getDistanceXY(pLoc) > Travel.MAX_WAYPOINT_DISTANCE then
        local short = pLoc:towards(first, Travel.MAX_WAYPOINT_DISTANCE)
        if not Travel.isObstructed(short) then return short end
    end
    if first then
        local sx = first.X > pLoc.X and 1 or (first.X < pLoc.X and -1 or 0)
        if sx ~= 0 then
            local l = pLoc:offset(sx * 10, 0)
            if not Travel.isObstructed(l) then return l end
        end
        local sy = first.Y > pLoc.Y and 1 or (first.Y < pLoc.Y and -1 or 0)
        if sy ~= 0 then
            local l = pLoc:offset(0, sy * 10)
            if not Travel.isObstructed(l) then return l end
        end
    end
    return nil
end

function Travel.buildPath(destination, step)
    local me = Poe.getLocalPlayer()
    if not me or not destination then return nil, nil end
    local pLoc = me:getLocation()
    local cells = core.nav.find_path({ x = math.floor(pLoc.X + 0.5), y = math.floor(pLoc.Y + 0.5) }, { x = math.floor(destination.X + 0.5), y = math.floor(destination.Y + 0.5) }, { max_expanded = 60000 })
    if not cells or #cells == 0 then return { destination }, { 0 } end
    step = step or 8
    local locations = {}
    for i = step, #cells, step do locations[#locations + 1] = Poe.Loc(cells[i].x, cells[i].y) end
    local last = cells[#cells]
    if #locations == 0 or locations[#locations].X ~= last.x or locations[#locations].Y ~= last.y then
        locations[#locations + 1] = Poe.Loc(last.x, last.y)
    end
    local costs = {}
    costs[#locations] = 0
    for i = #locations - 1, 1, -1 do costs[i] = costs[i + 1] + locations[i]:getDistanceXY(locations[i + 1]) end
    return locations, costs
end

function Travel.pointSegment(p, a, b)
    local abx, aby = b.X - a.X, b.Y - a.Y
    local len2 = abx * abx + aby * aby
    local t = 0
    if len2 > 0 then t = math.max(0, math.min(1, ((p.X - a.X) * abx + (p.Y - a.Y) * aby) / len2)) end
    local o = Poe.Loc(a.X + abx * t, a.Y + aby * t)
    return o:getDistanceXY(p), o
end

return Travel
