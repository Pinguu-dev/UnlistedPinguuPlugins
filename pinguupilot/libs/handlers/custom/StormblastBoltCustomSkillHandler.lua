local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local ROD_PATH = "Metadata/MiscellaneousObjects/StormBlastRod"

local H = SkillHandler:extend()

H.shortName = "[S] Stormblast Bolts"
H.description = "Plants bolts on Rare+ enemies until the rod limit around them is reached, then lets other skills run."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "stormblast_bolts"
end)

H.settings = {
    range = 70,
    useLimit = true,
    rareLimit = 25,
    uniqueLimitMultiplier = 3,
    radius = 20,
    minRarity = ERarity.Rare,
    canFly = true,
    improvedTargeting = true,
}

H.settingLabels = {
    useLimit = "Stop at the rod limit",
    rareLimit = "Rod limit on a Rare",
    uniqueLimitMultiplier = "Unique multiplier (times the Rare limit)",
    radius = "Count rods this close to the target",
    improvedTargeting = "Scan all Rare+ enemies, not only the target",
}

function H:weaponSetActive()
    local row = self:getSkillObject()
    if not row then return false, "skill not on this character" end
    local ok, why = self.runner.set_ok(self)
    if not ok then return false, why end
    if self.item.set == nil and row.weapon_ok == false then return false, "not on the active weapon set" end
    return true, nil
end

function H:rods()
    return Poe.cached("stormblast_rods", function()
        local out = {}
        for _, a in ipairs(Poe.getActorsByMetaPath(ROD_PATH)) do out[#out + 1] = a:getLocation() end
        return out
    end)
end

function H:rodCount(loc, size)
    local list = self:rods()
    if not loc then return #list end
    local r = (self.settings.radius or 20) + (size or 0)
    local n = 0
    for _, l in ipairs(list) do
        if l:getDistanceXY(loc) <= r then n += 1 end
    end
    return n
end

function H:rodLimit(rarity)
    if not self.settings.useLimit then return 0 end
    local limit = self.settings.rareLimit or 0
    if limit <= 0 then return 0 end
    if rarity >= ERarity.Unique then return limit * math.max(1, self.settings.uniqueLimitMultiplier or 1) end
    return limit
end

function H:eligible(a)
    if not a or not a:isAlive() then return false end
    local r = a:getRarity()
    if r < (self.settings.minRarity or 0) then return false end
    if not self:isInRange(a, self.settings.range, true, self.settings.canFly) then return false end
    local limit = self:rodLimit(r)
    if limit > 0 and self:rodCount(a:getLocation(), a:getObjectSize()) >= limit then return false end
    return true
end

function H:improvedTarget(target)
    if target and self:eligible(target) then return target end
    local best, bd, br, brods = nil, math.huge, -1, -1
    for _, a in ipairs(S.targets(self.settings.range + 10)) do
        if self:eligible(a) then
            local d, r, rods = a:getDistanceToPlayer(), a:getRarity(), self:rodCount(a:getLocation(), a:getObjectSize())
            if d < bd or (d == bd and (r > br or (r == br and rods > brods))) then best, bd, br, brods = a, d, r, rods end
        end
    end
    return best
end

function H:canUse(target)
    local active, off = self:weaponSetActive()
    if not active then return false, off end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.improvedTargeting then
        if not self:improvedTarget(target) then return false, "no eligible rare+ target" end
        return true, nil
    end
    if target == nil then return false, "no target" end
    if not self:eligible(target) then
        if target:getRarity() < (self.settings.minRarity or 0) then return false, "target rarity too low" end
        if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target not in range" end
        return false, "rod limit reached (" .. self:rodLimit(target:getRarity()) .. ")"
    end
    return true, nil
end

function H:use(target, location)
    if self.settings.improvedTargeting then target = self:improvedTarget(target) end
    self:super():use(target, location)
end

function H:getCurrentMaxSkillDistance()
    if not self:weaponSetActive() then return 0, false end
    return self.settings.range or 0, self.settings.canFly == true
end

function H:prefire(location)
    if not self:weaponSetActive() then return false end
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, self.settings.canFly) then return false end
    local limit = self:rodLimit(ERarity.Rare)
    if limit > 0 and self:rodCount(location, 0) >= limit then return false end
    self:super():use(nil, location)
    return true
end

function H:debugText()
    return ("rods on the map: %d"):format(self:rodCount(nil))
end

return H
