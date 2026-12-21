local Poe = require("poe")

local S = {}

function S.playerBuff(name)
    local me = Poe.getLocalPlayer()
    return me ~= nil and me:hasBuff(name)
end

function S.realStealth(h)
    return S.playerBuff("stealth") and h:getPlayerStat("in_stealth") > 0
end

function S.inStealth(h)
    return S.playerBuff("eclipse") or S.realStealth(h)
end

function S.shades(h)
    return h:getPlayerStat("number_of_active_shades")
end

function S.shadeLimit(h)
    return h:getStat("number_of_shades_limit")
end

function S.rawPlayerStat(name)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local v = me.e:get_stat(name)
    if type(v) == "number" then return v end
    return nil
end

function S.targets(range)
    return Poe.getPotentialCombatTargets(math.max(range or 120, 60))
end

function S.enemyInRange(h, range)
    if range == nil then range = 50 end
    if range <= 0 then return true end
    for _, a in ipairs(S.targets(range + 20)) do
        if a:isAlive() and a:getDistanceToPlayer() <= range and h:isInRange(a, range, true, true) then return true end
    end
    return false
end

function S.oneEnemy()
    return Poe.cached("oneEnemy", function()
        local n = 0
        for _, a in ipairs(S.targets(120)) do
            if a:isAlive() then n += 1 end
        end
        return n == 1
    end)
end

function S.impaleStacks(actor)
    if not actor then return 0 end
    local n = 0
    for _, b in ipairs(actor:getBuffs()) do
        if b:getKey() == "impaled_debuff" then n += b:getCharges() end
    end
    return n
end

function S.danger(loc)
    if not loc then return nil end
    return core.nav.get_danger({ x = loc.X, y = loc.Y })
end

function S.highDanger(loc)
    local d = S.danger(loc)
    return d ~= nil and d.high == true
end

function S.walkable(x, y)
    local c = core.nav.find_walkable_cell(x, y, 2)
    return c ~= nil and (c.x - x) ^ 2 + (c.y - y) ^ 2 <= 4
end

function S.coneAt()
    return Poe.cached("coneAt", function()
        for _, a in ipairs(S.targets(60)) do
            if a:isAlive() and a:getDistanceToPlayer() <= 40 then
                local ok, pat = pcall(a.e.get_damage_pattern, a.e)
                if ok and pat and tostring(pat.shape or ""):lower():find("cone") and (pat.length or 0) > 0 then
                    local reach = pat.length / Poe.CELL + a:getObjectSize() + 2
                    if a:getDistanceToPlayer() <= reach then return { at = a:getLocation() } end
                end
            end
        end
        return false
    end)
end

function S.actionState(entity)
    if not entity then return nil end
    local ok, st = pcall(entity.get_action_state, entity)
    if ok then return st end
    return nil
end

function S.clamp(origin, spot, reach)
    if origin:getDistanceXY(spot) <= reach then return spot end
    return origin:towards(spot, reach)
end

return S
