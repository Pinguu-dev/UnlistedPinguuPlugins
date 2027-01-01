local SkillHandler = require("handler")
local S = require("handlers.custom.shared")

local H = SkillHandler:extend()

H.shortName = "[S] Sandblast"
H.description = "Used when its Glory is full and the disk is not up. With Infernal Cry or Shock and Awe in the same rotation it waits until all of them are ready, then uses Infernal Cry, Shock and Awe and Sandblast in a row. Their place in the list does not matter."

H:setCanHandle(function(info)
    return info.id == "sandblast"
end)

H.settings = {
    range = 100,
    setupFirst = true,
    renewBelow = 3,
}

H.settingLabels = {
    setupFirst = "Infernal Cry and Shock and Awe first",
    renewBelow = "Renew when less than (s) are left",
}

local function left()
    local me = require("poe").getLocalPlayer()
    if not me or not me:hasBuff("sand_vortex") then return 0 end
    return me:getBuffTimeLeft("sand_vortex") or 0
end

function H:canUse(target)
    if left() > (self.settings.renewBelow or 0) then return false, "sandblast up" end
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
    return ("Glory %d | Sandblast %.0f s left"):format(self:getGlory(), left())
end

return H
