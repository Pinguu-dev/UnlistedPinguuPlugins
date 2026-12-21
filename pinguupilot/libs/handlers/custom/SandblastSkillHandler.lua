local SkillHandler = require("handler")
local S = require("handlers.custom.shared")

local H = SkillHandler:extend()

H.shortName = "[S] Sandblast"
H.description = "Glory buff when the sand disk is down and an enemy is already inside Range."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "sandblast"
end)

H.settings = {
    range = 100,
}

function H:canUse(target)
    if S.playerBuff("sandblast") then return false, "sandblast up" end
    if not S.enemyInRange(self, self.settings.range) then return false, "no enemy in range" end
    local ok, why = self:baseCanUse(nil)
    if not ok then return false, why end
    return true, nil
end

function H:use(target, location)
    self:useOnSelf()
end

function H:getActionFlag()
    return 0x0401
end

function H:debugText()
    return ("Glory %d | Sandblast %s"):format(self:getGlory(), S.playerBuff("sandblast") and "up" or "down")
end

return H
