local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local PainOfferingSkillHandler = require("handlers.PainOfferingSkillHandler")

local SoulOfferingSkillHandler = SkillHandler:extend()

SoulOfferingSkillHandler.shortName = "Soul Offering"
SoulOfferingSkillHandler.description = "Offers a skeleton minion while you do not have the infusion buff."

SoulOfferingSkillHandler:setCanHandle(function(info)
    return info.id == "power_offering"
end)

SoulOfferingSkillHandler.settings = {
    range = 80,
}

function SoulOfferingSkillHandler:getTargetableMinion()
    local me = Poe.getLocalPlayer()
    for _, minion in ipairs(me and me:getDeployedObjects() or {}) do
        if PainOfferingSkillHandler.isSkeleton(minion) and self:isInRange(minion, self.settings.range, true, true) then return minion end
    end
    return nil
end

function SoulOfferingSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target == nil then return false, "no target" end
    local me = Poe.getLocalPlayer()
    if me and me:hasBuff("infusion") then return false, "already have buff" end
    if self:getTargetableMinion() == nil then return false, "no targetable minion" end
    return true, nil
end

function SoulOfferingSkillHandler:use(target, location)
    local minion = self:getTargetableMinion()
    if minion then self:super():use(minion, nil) end
end

return SoulOfferingSkillHandler
