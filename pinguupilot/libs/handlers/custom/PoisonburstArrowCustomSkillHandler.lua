local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local PUSTULE_AO = "Metadata/Effects/Spells/bow_toxic_pustule/pustule_01.ao"
local DEFAULT_EXPLOSION = 25
local PUSTULE_SCALE = 2.5

local H = SkillHandler:extend()

H.shortName = "[S] Poisonburst Arrow"
H.description = "Picks its own target: first a Rare or Unique with enough Toxic Growth pustules (Uniques need twice as many), then any Rare or Unique whose pustules would hit something, then the biggest group, then the closest enemy. Far targets are shot slightly short so the explosion covers them."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "poisonburst_arrow"
end)

H.settings = {
    range = 80,
    explosionRadius = DEFAULT_EXPLOSION,
    prioritizeRareTargets = true,
    pustuleExplosionRadius = 12,
    minPustulesRare = 3,
    minEnemiesForGroup = 2,
}

H.settingLabels = {
    explosionRadius = "Explosion radius (25 = read from the skill)",
    prioritizeRareTargets = "Rare+ with enough pustules first",
    pustuleExplosionRadius = "Pustule radius",
    minPustulesRare = "Min pustules on Rares (Uniques x2)",
    minEnemiesForGroup = "Min enemies for a group",
}

function H:explosionRadius()
    local set = self.settings.explosionRadius or DEFAULT_EXPLOSION
    if set == DEFAULT_EXPLOSION then
        local stat = Poe.skillStat("plague_burst", "active_skill_area_of_effect_radius")
        if stat > 0 then return stat end
    end
    return set
end

function H:pustuleThreshold(rarity)
    if rarity < ERarity.Rare then return 0 end
    local base = self.settings.minPustulesRare or 3
    return rarity >= ERarity.Unique and base * 2 or base
end

local function collect(range)
    local out = {}
    for _, a in ipairs(S.targets(math.max(120, range + 40))) do
        if a:isAlive() then
            out[#out + 1] = { actor = a, loc = a:getLocation(), size = a:getObjectSize(), dist = a:getDistanceToPlayer(), rarity = a:getRarity() }
        end
    end
    return out
end

function H:visible(m)
    if m.los == nil then m.los = self:isInRange(m.actor, math.huge, true, true) end
    return m.los
end

function H:pustulesAt(m, pustules, radius)
    local n = 0
    for _, p in ipairs(pustules) do
        if p:getDistanceXY(m.loc) <= radius + m.size then n += 1 end
    end
    return n
end

function H:pustuleHits(m, pustules, radius, monsters)
    local reach = (self.settings.pustuleExplosionRadius or 12) * PUSTULE_SCALE
    local live = {}
    for _, p in ipairs(pustules) do
        if p:getDistanceXY(m.loc) <= radius then live[#live + 1] = p end
    end
    if #live == 0 then return 0 end
    local n = 0
    for _, o in ipairs(monsters) do
        for _, p in ipairs(live) do
            if p:getDistanceXY(o.loc) <= reach + o.size then
                n += 1
                break
            end
        end
    end
    return n
end

function H:groupSize(m, monsters, radius)
    local n = 0
    for _, o in ipairs(monsters) do
        if m.loc:getDistanceXY(o.loc) <= radius and self:visible(o) then n += 1 end
    end
    return n
end

function H:pick()
    local range = self.settings.range or 0
    local radius = self:explosionRadius()
    local monsters = collect(range)
    local valid = {}
    for _, m in ipairs(monsters) do
        if m.dist <= range + m.size and self:visible(m) then valid[#valid + 1] = m end
    end
    if #valid == 0 then return nil end

    local pustules = {}
    for _, p in ipairs(Poe.getActorsByAnimatedMetaPath(PUSTULE_AO)) do pustules[#pustules + 1] = p:getLocation() end
    if #pustules > 0 then
        local ready, rd = nil, math.huge
        local best, top = nil, -math.huge
        for _, m in ipairs(valid) do
            if m.rarity >= ERarity.Rare then
                local hits = self:pustuleHits(m, pustules, radius, monsters)
                if hits > 0 then
                    if self.settings.prioritizeRareTargets and m.dist < rd and self:pustulesAt(m, pustules, radius) >= self:pustuleThreshold(m.rarity) then
                        ready, rd = m, m.dist
                    end
                    local score = hits * 1000 - m.dist * 10
                    if score > top then best, top = m, score end
                end
            end
        end
        if ready or best then return ready or best end
    end

    local best, top = nil, -math.huge
    for _, m in ipairs(valid) do
        local size = self:groupSize(m, monsters, radius)
        if size >= (self.settings.minEnemiesForGroup or 2) then
            local score = size * 10000 - m.dist * 10
            if score > top then best, top = m, score end
        end
    end
    if best then return best end

    for _, m in ipairs(valid) do
        if not best or m.dist < best.dist then best = m end
    end
    return best
end

function H:optimalTarget()
    return Poe.cached("poisonburst:" .. tostring(self.item.uid), function() return self:pick() end)
end

function H:groundSpot(m)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local pLoc = me:getLocation()
    local radius = self:explosionRadius()
    local distance = pLoc:getDistanceXY(m.loc)
    if distance <= radius * 2 then return nil end
    return pLoc:towards(m.loc, math.max(radius, distance - radius * 0.5))
end

function H:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:optimalTarget() then return false, "no target in range" end
    return true, nil
end

function H:use(target, location)
    local m = self:optimalTarget()
    if not m then return end
    local spot = location or self:groundSpot(m)
    if spot then
        self:super():use(nil, spot)
    else
        self:super():use(m.actor, nil)
    end
end

function H:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

function H:debugText()
    return ("explosion radius in use: %.0f"):format(self:explosionRadius())
end

return H
