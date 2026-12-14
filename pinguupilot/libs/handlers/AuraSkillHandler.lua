local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local AuraSkillHandler = SkillHandler:extend()

AuraSkillHandler.shortName = "Aura"
AuraSkillHandler.description = "Turns the aura on while its conditions are met and off while they are not."

AuraSkillHandler:setCanHandle(function(info)
    return info.stat("skill_is_buff_skill") == 1 and info.stat("skill_is_persistent") == 1
end)

AuraSkillHandler.settings = {
    offInterval = 0,
    onInterval = 0,
    buggedCheck = false,
}

function AuraSkillHandler:setup()
    self.lastState = false
    self.lastStateChange = 0
end

function AuraSkillHandler:onPulse()
    local active = self:isAuraActive()
    if active ~= self.lastState then
        self.lastState = active
        self.lastStateChange = Poe.now()
    end
end

function AuraSkillHandler:canUse(target)
    if self:reservationPending() then return false, "waiting for the reservation to change" end
    local active = self:isAuraActive()
    local since = (Poe.now() - self.lastStateChange) / 1000
    if since < (active and self.settings.offInterval or self.settings.onInterval) then
        return false, "interval"
    end
    local ok, why = self:baseCanUse(target, { conditions = false, cost = false, cooldown = false })
    if not ok then return false, why end
    if not active and not self:checkCost() then return false, "not enough spirit" end
    local conditionsOk = self:checkConditions(target)
    if conditionsOk == active then return false, "aura state matches conditions" end
    return true, nil
end

function AuraSkillHandler:use(target, location)
    self:useAuraAction(not self:isAuraActive())
end

function AuraSkillHandler:isSkillBugged()
    if not self.settings.buggedCheck then return false, "bugged check disabled" end
    if self:isAuraActive() and not self:isAssociatedBuffActive() then return true, "aura buff not active" end
    return false, "ok"
end

return AuraSkillHandler
