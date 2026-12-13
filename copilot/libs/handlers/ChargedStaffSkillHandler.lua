local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local ChargedStaffSkillHandler = SkillHandler:extend()

ChargedStaffSkillHandler.shortName = "Charged Staff"
ChargedStaffSkillHandler.description = "Keeps Charged Staff stacked while enough power charges are up, and refreshes before they expire."

ChargedStaffSkillHandler:setCanHandle(function(info)
    return info.id == "charged_staff"
end)

ChargedStaffSkillHandler.settings = {
    minPowerCharges = 3,
    maxStack = 3,
    refreshAtSeconds = 2,
    refreshBeforePowerChargesExpireSeconds = 2,
}

local function find_buff(name)
    local me = Poe.getLocalPlayer()
    for _, b in ipairs(me and me:getBuffs() or {}) do
        if b:getKey() == name then return b end
    end
    return nil
end

function ChargedStaffSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local power = find_buff("power_charge")
    if power == nil then return false, "no power charges" end
    if self.settings.refreshBeforePowerChargesExpireSeconds > power:getTimeLeft() then return true, "power charges will expire" end
    if power:getCharges() < self.settings.minPowerCharges then return false, "not enough power charges" end
    local buff = find_buff("charged_staff_stack")
    if buff and buff:getCharges() >= self.settings.maxStack and buff:getTimeLeft() > self.settings.refreshAtSeconds then
        return false, "no need to buff"
    end
    return true, nil
end

function ChargedStaffSkillHandler:use(target, location)
    return self:super():use(nil, nil)
end

return ChargedStaffSkillHandler
