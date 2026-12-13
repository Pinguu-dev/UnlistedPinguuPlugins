local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local DebugSpamSkillHandler = SkillHandler:extend()

DebugSpamSkillHandler.shortName = "[DEBUG] Spam"
DebugSpamSkillHandler.description = "Debugging handler without extra logic: spams the skill on the base checks alone."

function DebugSpamSkillHandler:canUse(target)
    return self:baseCanUse(target)
end

function DebugSpamSkillHandler:use(target, location)
    local me = Poe.getLocalPlayer()
    local pLoc = me and me:getLocation()
    local tLoc = target and target:getLocation()
    if pLoc and tLoc and tLoc:getDistanceXY(pLoc) < 80 then
        return self:super():use(target, tLoc)
    end
    if pLoc and location and pLoc:getDistanceXY(location) < 80 then
        return self:super():use(nil, location)
    end
    return self:super():use(nil, pLoc)
end

return DebugSpamSkillHandler
