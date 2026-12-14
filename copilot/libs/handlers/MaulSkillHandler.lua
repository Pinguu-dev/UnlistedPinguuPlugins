local SkillHandler = require("handler")

local MaulSkillHandler = SkillHandler:extend()

MaulSkillHandler.shortName = "Maul"
MaulSkillHandler.description = "Bear Maul. For the Maul then Furious Slam combo add Maul with standing = Standing first, then Furious Slam."

MaulSkillHandler:setCanHandle(function(info)
    return info.id == "bear_maul"
end)

MaulSkillHandler.settings = {
    requireTarget = true,
    range = 20,
    standing = "Ignore",
}
MaulSkillHandler.settingOptions = {
    standing = { "Ignore", "Standing", "Not Standing" },
}

function MaulSkillHandler:canUse(target)
    if self.settings.requireTarget then
        if target == nil then return false, "no target" end
        if not self:isInRange(target, self.settings.range, true, false) then return false, "target out of range" end
    end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.standing == "Standing" and not self:isBearStanding() then return false, "not standing" end
    if self.settings.standing == "Not Standing" and self:isBearStanding() then return false, "standing" end
    return true, nil
end

function MaulSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, false
end

return MaulSkillHandler
