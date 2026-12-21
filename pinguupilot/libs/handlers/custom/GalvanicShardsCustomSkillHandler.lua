local SkillHandler = require("handler")
local Crossbow = require("handlers.CrossbowSkillHandler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local LIGHTLESS = { "abyss_lightless_well_immune", "abyss_lightless_well" }
local GROUND_FRACTIONS = { 0.3, 0.45, 0.6, 0.75 }

local H = Crossbow:extend()

H.shortName = "[S] Galvanic Shards"
H.description = "Cone pack shot: picks the enemy whose cone hits the most, can aim at the ground in front of a far pack. Skips Abyss bosses while they are invulnerable and clears the adds."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "galvanic_shards"
end)

H.settings = {
    range = 60,
    canFly = true,
    minEnemiesForGroup = 3,
    swarmRange = 20,
    coneAngle = 90,
    skipUndamageable = true,
    improvedRarityTargeting = true,
    abyssFocus = true,
    targetMetaSubstring = "Metadata/Monsters/LeagueAbyss",
    minTargetRarity = ERarity.White,
}

H.settingLabels = { minEnemiesForGroup = "Min pack size", swarmRange = "Melee range (always aim direct)", targetMetaSubstring = "Abyss boss path", minTargetRarity = "Min boss rarity", abyssFocus = "Focus Abyss boss when hittable" }

local function hasAny(a, list)
    for _, n in ipairs(list) do
        if a:hasBuff(n) then return true end
    end
    return false
end

function H:damageable(a)
    if not a or not a:isAlive() then return false end
    if not self.settings.skipUndamageable then return true end
    if hasAny(a, LIGHTLESS) then return false end
    return a:isAttackable()
end

function H:isAbyss(a)
    if a:getRarity() < (self.settings.minTargetRarity or 0) then return false end
    local m = (self.settings.targetMetaSubstring or ""):lower()
    if m == "" then return false end
    return a:getMetaPath():lower():find(m, 1, true) ~= nil or a:getAnimatedMetaPath():lower():find(m, 1, true) ~= nil
end

function H:invulnerable(a)
    return hasAny(a, LIGHTLESS) or not a:isAttackable()
end

function H:targets()
    return Poe.cached("galvanic_targets", function()
        local out = {}
        for _, a in ipairs(S.targets((self.settings.range or 60) + 20)) do
            if self:damageable(a) and not (self:isAbyss(a) and self:invulnerable(a)) then out[#out + 1] = a end
        end
        return out
    end)
end

function H:inCone(pLoc, aim, mLoc, size)
    local dx, dy = mLoc.X - pLoc.X, mLoc.Y - pLoc.Y
    local d = math.sqrt(dx * dx + dy * dy)
    if d > (self.settings.range or 60) + size then return false end
    if d <= 0 then return true end
    local ax, ay = aim.X - pLoc.X, aim.Y - pLoc.Y
    local al = math.sqrt(ax * ax + ay * ay)
    if al <= 0 then return true end
    return (dx / d) * (ax / al) + (dy / d) * (ay / al) >= math.cos(math.rad((self.settings.coneAngle or 90) / 2))
end

function H:hitsAt(aim)
    local me = Poe.getLocalPlayer()
    if not me or not aim then return 0 end
    local pLoc = me:getLocation()
    local n = 0
    for _, a in ipairs(self:targets()) do
        if self:inCone(pLoc, aim, a:getLocation(), a:getObjectSize()) then n += 1 end
    end
    return n
end

function H:groundAim(pLoc, anchor)
    local dist = pLoc:getDistanceXY(anchor)
    if dist <= (self.settings.swarmRange or 20) then return nil, 0 end
    local best, bh = nil, 0
    for _, f in ipairs(GROUND_FRACTIONS) do
        local d = math.min(dist * f, (self.settings.range or 60) * 0.92)
        if d >= 5 then
            local loc = pLoc:towards(anchor, d)
            local h = self:hitsAt(loc)
            if h > bh then best, bh = loc, h end
        end
    end
    return best, bh
end

function H:evaluate(a)
    local me = Poe.getLocalPlayer()
    local pLoc = me:getLocation()
    local loc = a:getLocation()
    local hits = self:hitsAt(loc)
    if pLoc:getDistanceXY(loc) <= (self.settings.swarmRange or 20) then return loc, hits, false end
    local g, gh = self:groundAim(pLoc, loc)
    if g and gh >= (self.settings.minEnemiesForGroup or 3) and gh > hits then return g, gh, true end
    return loc, hits, false
end

function H:pick(preferred)
    return Poe.cached("galvanic_pick:" .. tostring(self), function()
        local me = Poe.getLocalPlayer()
        if not me then return false end
        local range = self.settings.range or 60
        if self.settings.abyssFocus then
            for _, a in ipairs(S.targets(range + 20)) do
                if self:isAbyss(a) and not self:invulnerable(a) and self:isInRange(a, range, true, self.settings.canFly) then
                    local loc, hits, ground = self:evaluate(a)
                    return { anchor = a, loc = loc, hits = hits, ground = ground }
                end
            end
        end
        local best, bs = nil, -math.huge
        local minGroup = self.settings.minEnemiesForGroup or 3
        for _, a in ipairs(self:targets()) do
            if self:isInRange(a, range, true, self.settings.canFly) then
                local d = a:getDistanceToPlayer()
                local loc, hits, ground = self:evaluate(a)
                local score = hits * hits * 800 + (hits >= minGroup and 4000 or 0) + a:getRarity() * 300 + math.max(0, range - d) * 3 - d * 15
                if preferred and preferred:getActorId() == a:getActorId() then score += 1500 end
                if self.settings.improvedRarityTargeting and a:getRarity() >= ERarity.Rare then score += 1000 end
                if score > bs then best, bs = { anchor = a, loc = loc, hits = hits, ground = ground }, score end
            end
        end
        return best or false
    end)
end

function H:canUse(target)
    if not self:isAmmoLoaded() then return self:baseCanUse(target) end
    local p = self:pick(target)
    if not p then return false, "no valid target" end
    local ok, why = self:baseCanUse(p.anchor)
    if not ok then return false, why end
    if p.ground and not self:isInRange(p.loc, self.settings.range, true, self.settings.canFly) then return false, "cast location out of range" end
    self.lastHits = p.hits
    return true, nil
end

function H:use(target, location)
    if not self:isAmmoLoaded() then return Crossbow.use(self, target, location) end
    local p = self:pick(target)
    if not p then return end
    if p.ground then
        self:super():use(nil, p.loc)
    else
        self:super():use(p.anchor, p.loc)
    end
end

function H:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly ~= false
end

function H:debugText()
    return "last cone hits: " .. tostring(self.lastHits or "-")
end

return H
