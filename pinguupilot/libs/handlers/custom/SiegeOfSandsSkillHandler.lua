local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local FULLY_BROKEN = "broken_armour_debuff"
local SUNDERED = "sundered_armour"
local CONFIRM_MS = 5000

local H = SkillHandler:extend()

H.shortName = "[S] Siege"
H.description = "Unique sword dash on a fully armour-broken enemy at or above Min Rarity. After a dash it holds until Sundered Armour confirms the hit, and dashes the same enemy again only when Sundered Armour is gone. Never stops the dash (that crashes the client)."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "siege_of_sands" or info.name == "Siege of Sands"
end)

H.settings = {
    range = 110,
    minRarity = ERarity.Rare,
}

function H:waitingConfirm()
    if self.pendingId == nil then return false end
    local e = core.object_manager.get_entity(self.pendingId)
    local a = e and Poe.wrap(e)
    if not a or not a:isCurrentlyLiveObject() or a:hasBuff(SUNDERED) or Poe.now() - self.pendingAt >= CONFIRM_MS then
        self.pendingId = nil
        return false
    end
    return true
end

function H:siegeTarget(target)
    local range = self.settings.range or 110
    local minRarity = math.max(0, self.settings.minRarity or ERarity.Rare)
    local best, br, bd = nil, -1, math.huge
    local sawRarity, sawBroken, sawSundered = false, false, false
    local function consider(a)
        if not a or not a:isAlive() then return end
        local r = a:getRarity()
        if r < minRarity then return end
        sawRarity = true
        if not a:hasBuff(FULLY_BROKEN) then return end
        sawBroken = true
        if a:hasBuff(SUNDERED) then
            sawSundered = true
            return
        end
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
    elseif sawSundered then
        self.reason = "sundered"
    else
        self.reason = "range"
    end
    return best
end

function H:canUse(target)
    if self:isCurrentAction() then return false, "channel" end
    if self:waitingConfirm() then return false, "confirm" end
    if Poe.now() - (self.lastUseTick or 0) < 1000 then return false, "cooldown" end
    local a = self:siegeTarget(target)
    if not a then return false, self.reason or "armour" end
    local ok, why = self:baseCanUse(a)
    if not ok then return false, why end
    self.picked = a
    return true, nil
end

function H:use(target, location)
    if not self:canUse(target) then return end
    local a = self.picked
    local before = self.lastUseTick
    self:super():use(a, a:getLocation())
    if self.lastUseTick ~= before then self.pendingId, self.pendingAt = a:getActorId(), self.lastUseTick end
end

function H:updateTarget(target)
end

function H:stopAttacking()
end

function H:getActionFlag()
    return 0x0401
end

function H:debugText()
    return ("Glory %d | %s"):format(self:getGlory(), self.pendingId and "waiting for Sundered Armour" or "target: fully broken armour")
end

return H
