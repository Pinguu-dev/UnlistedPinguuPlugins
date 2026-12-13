local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local UnboundAvatarSkillHandler = SkillHandler:extend()

UnboundAvatarSkillHandler.shortName = "Unbound Avatar"
UnboundAvatarSkillHandler.description = "Activates Unbound Avatar on yourself once Unbound Fury reaches 100."

UnboundAvatarSkillHandler:setCanHandle(function(info)
    return info.id == "ailment_bearer"
end)

function UnboundAvatarSkillHandler:getUnboundFury()
    local me = Poe.getLocalPlayer()
    return me and me:getBuffCharges("ailment_bearer_activation_buff") or 0
end

function UnboundAvatarSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:getUnboundFury() < 100 then return false, "not enough unbound fury" end
    return true, nil
end

function UnboundAvatarSkillHandler:use(target, location)
    self:useOnSelf()
end

return UnboundAvatarSkillHandler
