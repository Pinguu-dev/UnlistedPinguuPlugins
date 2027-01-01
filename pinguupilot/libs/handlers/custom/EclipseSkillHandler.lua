local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")

local H = SkillHandler:extend()

H.shortName = "[S] Eclipse"
H.description = "Glory buff on yourself. Needs the Glory, at least Min Darkness and an enemy inside Range. Range does not pull you closer."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "eclipse"
end)

H.settings = {
    minDarkness = 10,
    range = 100,
}

H.settingLabels = { minDarkness = "Min Darkness", range = "Enemy within (0 = always)" }

function H:darkness()
    return S.rawPlayerStat("current_darkness") or 0
end

function H:canUse(target)
    if S.playerBuff("eclipse") then return false, "eclipse up" end
    local d = self:darkness()
    if d < (self.settings.minDarkness or 0) then return false, "darkness " .. d end
    if not S.enemyInRange(self, self.settings.range) then return false, "no enemy in range" end
    local ok, why = self:baseCanUse(nil)
    if not ok then return false, why end
    return true, nil
end

function H:use(target, location)
    if not self:canUse(target) then return end
    self:useOnSelf()
end

function H:getActionFlag()
    return 0x0401
end

function H:debugText()
    return ("Glory %d | Darkness %s | Eclipse %s"):format(self:getGlory(), tostring(self:darkness()), S.playerBuff("eclipse") and "up" or "down")
end

return H
