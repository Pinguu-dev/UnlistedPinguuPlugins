local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local TORNADO_AOS = {
    "Metadata/Effects/Spells/bow_tornado_shot/tornado.ao",
    "Metadata/Effects/Microtransactions/Misc/uniques/TheFlameOfHope/tornado.ao",
}

local H = SkillHandler:extend()

H.shortName = "[S] Gas Arrow"
H.description = "Prefers a Blazing Vortex or Tornado Shot near the target. With 'Only into a tornado' on it holds fire when none is in range, otherwise it shoots the target when it has at least the chosen rarity."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "gas_arrow"
end)

H.settings = {
    range = 80,
    canFly = true,
    tornadoRadius = 60,
    onlyVortex = true,
    minRarity = ERarity.White,
}

H.settingLabels = { tornadoRadius = "Tornado this close to the target", onlyVortex = "Only into a tornado", minRarity = "Min rarity without a tornado" }

function H:onlyVortex()
    return self.settings.onlyVortex ~= false
end

function H:meetsFallbackRarity(target)
    return target ~= nil and target:getRarity() >= (self.settings.minRarity or ERarity.White)
end

function H:tornadoes()
    return Poe.cached("gas_tornadoes", function()
        local out = {}
        for _, ao in ipairs(TORNADO_AOS) do
            for _, a in ipairs(Poe.getActorsByAnimatedMetaPath(ao)) do out[#out + 1] = a:getLocation() end
        end
        if #out == 0 then
            for _, a in ipairs(Poe.getActorsByAnimatedContains("tornado")) do out[#out + 1] = a:getLocation() end
        end
        return out
    end)
end

function H:tornadoNear(target, location)
    local origin = location or (target and target:getLocation())
    if not origin then return nil end
    local best, bd = nil, math.huge
    for _, loc in ipairs(self:tornadoes()) do
        local d = loc:getDistanceXY(origin)
        if d <= (self.settings.tornadoRadius or 60) and d < bd and self:isInRange(loc, self.settings.range or 0, true, self.settings.canFly ~= false) then
            best, bd = loc, d
        end
    end
    return best
end

function H:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:tornadoNear(target, nil) then return true, nil end
    if self:onlyVortex() then return false, "no tornado" end
    if not self:meetsFallbackRarity(target) then return false, "target rarity too low" end
    local near, far = self:isInRange(target, self.settings.range, true, self.settings.canFly ~= false)
    if not near then return false, far or "target out of range" end
    return true, nil
end

function H:use(target, location)
    if not self:baseCanUse(target) then return end
    local loc = self:tornadoNear(target, location)
    if loc then
        self:super():use(nil, loc)
        return
    end
    if self:onlyVortex() or not self:meetsFallbackRarity(target) then return end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly ~= false) then return end
    self:super():use(target, location)
end

function H:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:tornadoNear(nil, location) then return false end
    self:use(nil, location)
    return true
end

function H:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly ~= false
end

function H:debugText()
    return ("tornadoes seen: %d"):format(#self:tornadoes())
end

return H
