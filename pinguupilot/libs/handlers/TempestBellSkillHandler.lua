local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local TempestBellSkillHandler = SkillHandler:extend()

TempestBellSkillHandler.shortName = "Tempest Bell"
TempestBellSkillHandler.description = "Places Tempest Bell near the target while below the bell limit."

TempestBellSkillHandler:setCanHandle(function(info)
    return info.id == "tempest_bell"
end)

TempestBellSkillHandler.settings = {
    range = 30,
    canFly = false,
}

function TempestBellSkillHandler:getActiveBellCount()
    local me = Poe.getLocalPlayer()
    local count = 0
    for _, buff in ipairs(me and me:getBuffs() or {}) do
        if buff:getKey() == "tempest_bell_active" and buff:getAssociatedSkillId() == self.skillId then
            count = count + math.max(1, buff:getCharges())
        end
    end
    return count
end

function TempestBellSkillHandler:getBellLimit()
    local n = self:getStat("number_of_tempest_bell_allowed")
    return n > 0 and n or 1
end

function TempestBellSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    if self:getActiveBellCount() >= self:getBellLimit() then return false, "too many active bells" end
    return true, nil
end

function TempestBellSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly ~= false
end

return TempestBellSkillHandler
