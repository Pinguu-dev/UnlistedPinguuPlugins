local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local SummonSkillHandler = SkillHandler:extend()

SummonSkillHandler.shortName = "Summon"
SummonSkillHandler.description = "Keeps the wanted number of persistent minions summoned."

SummonSkillHandler:setCanHandle(function(info)
    return info.stat("skill_creates_minions") > 0 and info.stat("skill_is_persistent") == 1
end)

SummonSkillHandler.settings = {
    summonCount = 1,
}

function SummonSkillHandler:canUse(target)
    if self:reservationPending() then return false, "waiting for the reservation to change" end
    local ok, why = self:baseCanUse(target, { cost = false, cooldown = false })
    if not ok then return false, why end
    local used = self:countUsedWithWeapon()
    if used == self:getMaxPossibleSummons() and self:getActualCount() == used then
        return false, "already have max summons"
    end
    return true, nil
end

function SummonSkillHandler:getActualCount()
    local count = 0
    for _, b in ipairs(self:getAssociatedBuffs()) do
        if b:getKey() == "minion_reserve_buff" then count = count + 1 end
    end
    return count
end

function SummonSkillHandler:getMaxPossibleSummons()
    local cost = self:getStat("spirit_reservation")
    if cost <= 0 then return self.settings.summonCount end
    local me = Poe.getLocalPlayer()
    local available = (me and me:getSpirit() or 0) + cost * self:countUsedWithWeapon()
    return math.min(math.floor(available / cost), self.settings.summonCount)
end

function SummonSkillHandler:use(target, location)
    local count = self:getMaxPossibleSummons()
    if count == self:countUsedWithWeapon() then count = count - 1 end
    self:useAuraAction(count)
end

return SummonSkillHandler
