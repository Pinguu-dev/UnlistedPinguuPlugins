local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local LightningSpearSkillHandler = SkillHandler:extend()

LightningSpearSkillHandler.shortName = "Lightning Spear"
LightningSpearSkillHandler.description = "Throws Lightning Spear; optionally only once enough voltaic charges are stored (or after standing still a while)."

LightningSpearSkillHandler:setCanHandle(function(info)
    return info.id == "lightning_burst"
end)

LightningSpearSkillHandler.settings = {
    range = 80,
    checkVoltaicCharge = false,
    minVoltaicCharges = 10,
    ignoreVoltaicChargesStandingStill = false,
    ignoreVoltaicChargesStandingStillDuration = 300,
}

function LightningSpearSkillHandler:setup()
    self.lastPlayerMove = 0
end

function LightningSpearSkillHandler:onPulse()
    local me = Poe.getLocalPlayer()
    if me and me:isMoving() then self.lastPlayerMove = Poe.now() end
end

function LightningSpearSkillHandler:getVoltaicCharges()
    for _, b in ipairs(self:getAssociatedBuffs()) do
        if b:getKey() == "support_static_charge" then return b:getCharges() end
    end
    return 0
end

function LightningSpearSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target out of range" end
    if self.settings.checkVoltaicCharge then
        local still = self.settings.ignoreVoltaicChargesStandingStill
            and (Poe.now() - self.lastPlayerMove) > self.settings.ignoreVoltaicChargesStandingStillDuration
        if not still and self:getVoltaicCharges() < self.settings.minVoltaicCharges then
            return false, "not enough voltaic charges"
        end
    end
    return true, nil
end

function LightningSpearSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

return LightningSpearSkillHandler
