local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local EXPLOSIVE_SPEAR_AO = "Metadata/Effects/Spells/spear_mine/projectile_01.ao"

local ExplosiveSpearSkillHandler = SkillHandler:extend()

ExplosiveSpearSkillHandler.shortName = "Explosive Spear"
ExplosiveSpearSkillHandler.description = "Throws Explosive Spears until the limit is reached near the target (Target), near any enemy (AnyMob) or overall (AnySpears)."

ExplosiveSpearSkillHandler.settings = {
    range = 60,
    radius = 30,
    canFly = true,
    limit = 2,
    limitAuto = true,
    countMode = "Target",
}
ExplosiveSpearSkillHandler.settingOptions = {
    countMode = { "Target", "AnyMob", "AnySpears" },
}

function ExplosiveSpearSkillHandler:onPulse()
    if self.settings.limitAuto then
        local n = self:getStat("number_of_remote_spear_mines_allowed")
        if n > 0 then self.settings.limit = n end
    end
end

function ExplosiveSpearSkillHandler:getExistingCount(location)
    local count = 0
    for _, spear in ipairs(Poe.getActorsByAnimatedMetaPath(EXPLOSIVE_SPEAR_AO)) do
        if spear:isCurrentlyLiveObject() then
            if spear:isMoving() then
                count = count + 1
            elseif self.settings.countMode == "Target" then
                if spear:getLocation():getDistanceXY(location) <= self.settings.radius then count = count + 1 end
            elseif self.settings.countMode == "AnyMob" then
                if spear:getCloseAttackableEnemyCount(self.settings.radius) > 0 then count = count + 1 end
            else
                count = count + 1
            end
        end
    end
    if self:isCurrentAction() then
        count = count + 1
    elseif count == 0 and self:castPendingNear(location, self.settings.radius) then
        count = 1
    end
    return count
end

function ExplosiveSpearSkillHandler:getFrenzyCharges()
    local me = Poe.getLocalPlayer()
    return me and me:getBuffCharges("frenzy_charge") or 0
end

function ExplosiveSpearSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    if self:getExistingCount(target:getLocation()) >= self.settings.limit and self:getFrenzyCharges() == 0 then
        return false, "too many existing spears"
    end
    return true, nil
end

function ExplosiveSpearSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly == true
end

function ExplosiveSpearSkillHandler:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, true) then return false end
    if self:getExistingCount(location) >= self.settings.limit then return false end
    self:use(nil, location)
    return true
end

return ExplosiveSpearSkillHandler
