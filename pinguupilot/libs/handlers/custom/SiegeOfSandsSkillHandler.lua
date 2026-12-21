local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local FULLY_BROKEN = "broken_armour_debuff"

local H = SkillHandler:extend()

H.shortName = "[S] Siege"
H.description = "Unique sword dash on a fully armour-broken enemy at or above Min Rarity. Never stops the dash (that crashes the client)."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "siege_of_sands" or info.name == "Siege of Sands"
end)

H.settings = {
    range = 110,
    minRarity = ERarity.Rare,
}

function H:siegeTarget(target)
    local range = self.settings.range or 110
    local minRarity = math.max(0, self.settings.minRarity or ERarity.Rare)
    local best, br, bd = nil, -1, math.huge
    local sawRarity, sawBroken = false, false
    local function consider(a)
        if not a or not a:isAlive() then return end
        local r = a:getRarity()
        if r < minRarity then return end
        sawRarity = true
        if not a:hasBuff(FULLY_BROKEN) then return end
        sawBroken = true
        local d = a:getDistanceToPlayer()
        if d > range or not self:isInRange(a, range, true, true) then return end
        if r > br or (r == br and d < bd) then best, br, bd = a, r, d end
    end
    for _, a in ipairs(S.targets(range + 10)) do consider(a) end
    consider(target)
    if best then
        self.reason = nil
    elseif not sawRarity then
        self.reason = "rarity"
    elseif not sawBroken then
        self.reason = "armour"
    else
        self.reason = "range"
    end
    return best
end

function H:canUse(target)
    if self:isCurrentAction() then return false, "channel" end
    if Poe.now() - (self.lastUseTick or 0) < 1000 then return false, "cooldown" end
    local a = self:siegeTarget(target)
    if not a then return false, self.reason or "armour" end
    local ok, why = self:baseCanUse(a)
    if not ok then return false, why end
    self.picked = a
    return true, nil
end

function H:use(target, location)
    if self:isCurrentAction() then return end
    local a = self.picked or self:siegeTarget(target)
    self.picked = nil
    if not a or not a:isAlive() then return end
    self:super():use(a, a:getLocation())
end

function H:updateTarget(target)
end

function H:stopAttacking()
end

function H:getActionFlag()
    return 0x0401
end

function H:debugText()
    return ("Glory %d | target: fully broken armour"):format(self:getGlory())
end

return H
