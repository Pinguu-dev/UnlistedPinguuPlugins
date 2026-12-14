local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local TotemSkillHandler = SkillHandler:extend()

TotemSkillHandler.shortName = "Totem (generic)"
TotemSkillHandler.description = "Places totems near the target until the wanted number of totems covers it."
TotemSkillHandler.totemPath = ""

TotemSkillHandler.settings = {
    range = 80,
    radius = 80,
    radiusAuto = true,
    count = 1,
}

function TotemSkillHandler:setup()
    self.usingLast = false
end

function TotemSkillHandler:onPulse()
    if self.settings.radiusAuto then
        local r = self:getStat("totem_range")
        if r > 0 then self.settings.radius = r end
    end
    self.usingNow = self:isCurrentAction()
end

function TotemSkillHandler:isTotem(actor)
    if self.totemPath == "" then return true end
    return actor:getAnimatedMetaPath() == self.totemPath
end

function TotemSkillHandler:countTotems(target)
    local tLoc = target:getLocation()
    local count = 0
    local me = Poe.getLocalPlayer()
    for _, actor in ipairs(me and me:getDeployedObjects() or {}) do
        if self:isTotem(actor) and actor:getLocation():getDistanceXY(tLoc) <= self.settings.radius and actor:hasLineOfSightTo(tLoc, true) then
            count = count + 1
        end
    end
    if count == 0 and self:castPendingNear(tLoc, self.settings.radius) then count = 1 end
    return count
end

function TotemSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target is out of range" end
    if self:countTotems(target) >= self.settings.count then return false, "enough totems" end
    if self.usingNow then return false, "preventing double cast" end
    return true, nil
end

function TotemSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, true
end

return TotemSkillHandler
