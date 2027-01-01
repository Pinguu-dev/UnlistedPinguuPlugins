local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local PUSTULE_AO = "Metadata/Effects/Spells/bow_toxic_pustule/pustule_01.ao"

local H = SkillHandler:extend()

H.shortName = "[S] Toxic Growth"
H.description = "Builds Toxic Growth pustules on targets of the minimum rarity until the limit is reached, Uniques and Rares first. With the pustule limit off it simply casts on the closest target that passes the rarity check."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "poisonbloom_arrow"
end)

H.settings = {
    range = 80,
    pustuleRadiusAuto = true,
    pustuleExplosionRadius = 30,
    requireMinRarity = true,
    minRarity = ERarity.Rare,
    enablePustulePriority = true,
    pustuleLimitRare = 3,
    pustuleLimitUnique = 6,
    pustuleTimeoutSeconds = 15,
}

H.settingLabels = {
    pustuleRadiusAuto = "Read the pustule radius from the skill",
    pustuleExplosionRadius = "Pustule radius",
    requireMinRarity = "Require the minimum rarity",
    minRarity = "Minimum rarity (also for the pustule limit)",
    enablePustulePriority = "Stop at the pustule limit",
    pustuleLimitRare = "Pustule limit on Rares and below",
    pustuleLimitUnique = "Pustule limit on Uniques",
    pustuleTimeoutSeconds = "Ignore pustules older than (s)",
}

function H:setup()
    self.seen = {}
end

function H:onPulse()
    if not self.settings.pustuleRadiusAuto then return end
    local stat = self:getStat("active_skill_area_of_effect_radius")
    if stat > 0 then self.settings.pustuleExplosionRadius = math.floor(stat * 2.5) end
end

function H:pustules()
    return Poe.cached("toxic_pustules:" .. tostring(self.item.uid), function()
        local now = Poe.now()
        local maxAge = (self.settings.pustuleTimeoutSeconds or 15) * 1000
        local seen, out = {}, {}
        for _, p in ipairs(Poe.getActorsByAnimatedMetaPath(PUSTULE_AO)) do
            if p:isAlive() or p:getMaxHp() <= 0 then
                local id = p:getActorId()
                local since = self.seen[id] or now
                seen[id] = since
                if now - since <= maxAge then out[#out + 1] = p:getLocation() end
            end
        end
        self.seen = seen
        return out
    end)
end

function H:countPustules(loc, size)
    local reach = (self.settings.pustuleExplosionRadius or 30) + size
    local n = 0
    for _, p in ipairs(self:pustules()) do
        if p:getDistanceXY(loc) <= reach then n += 1 end
    end
    return n
end

function H:limitFor(rarity)
    if rarity >= ERarity.Unique then return self.settings.pustuleLimitUnique or 6 end
    return self.settings.pustuleLimitRare or 3
end

function H:score(a)
    local range = self.settings.range or 0
    local distance = a:getDistanceToPlayer()
    if distance >= range then return 0 end
    local rarity = a:getRarity()
    local limited = self.settings.enablePustulePriority
    if (limited or self.settings.requireMinRarity) and rarity < (self.settings.minRarity or ERarity.Rare) then return 0 end
    if not a:isAlive() or not self:isInRange(a, range, true, true) then return 0 end
    local score = 1 / (distance + 1)
    if not limited then return score end
    local missing = self:limitFor(rarity) - self:countPustules(a:getLocation(), a:getObjectSize())
    if missing <= 0 then return 0 end
    local bonus = rarity >= ERarity.Unique and 2 or rarity >= ERarity.Rare and 1.5 or 1
    return score * (3 + missing * 0.5) * bonus
end

function H:castSpot()
    return Poe.cached("toxic_growth_spot:" .. tostring(self.item.uid), function()
        local best, top = nil, 0
        for _, a in ipairs(S.targets(self.settings.range)) do
            local score = self:score(a)
            if score > top then best, top = a, score end
        end
        return best and best:getLocation()
    end)
end

function H:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:castSpot() then return false, "no target needs pustules" end
    return true, nil
end

function H:use(target, location)
    local spot = location or self:castSpot()
    if spot then self:super():use(nil, spot) end
end

function H:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, true) then return false end
    self:use(nil, location)
    return true
end

function H:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

function H:debugText()
    return ("pustules counted: %d"):format(#self:pustules())
end

return H
