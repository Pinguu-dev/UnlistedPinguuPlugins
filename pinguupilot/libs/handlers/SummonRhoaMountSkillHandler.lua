local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local RHOA_AOS = {
    ["Metadata/Monsters/Mounts/Rhoa/RhoaMountPlayerSummoned.ao"] = true,
    ["Metadata/Monsters/Mounts/Rhoa/HonourGuardRhoa/HonourGuardRhoaMountPlayerSummoned.ao"] = true,
    ["Metadata/Monsters/Mounts/Rhoa/DeliriumRhoa/DeliriumRhoaMountPlayerSummoned.ao"] = true,
}

local SummonRhoaMountSkillHandler = SkillHandler:extend()

SummonRhoaMountSkillHandler.shortName = "Summon Rhoa Mount"
SummonRhoaMountSkillHandler.description = "Summons the Rhoa and mounts it out of combat when it is safe. Dismounts on heavy stun build-up or on strong targets."

SummonRhoaMountSkillHandler:setCanHandle(function(info)
    return info.id == "summon_rhoa_mount"
end)

SummonRhoaMountSkillHandler.settings = {
    onlyOutOfCombat = true,
    superSafeMounting = false,
    autoDismount = true,
    autoDismountPercentage = 50,
    autoDismountOnTarget = false,
    autoDismountOnTargetRarity = ERarity.Unique,
}

function SummonRhoaMountSkillHandler.GetRhoa()
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    for _, actor in ipairs(me:getDeployedObjects()) do
        if RHOA_AOS[actor:getAnimatedMetaPath()] and actor:isAlive() then return actor end
    end
    return nil
end

function SummonRhoaMountSkillHandler.IsMounted()
    local rhoa = SummonRhoaMountSkillHandler.GetRhoa()
    local me = Poe.getLocalPlayer()
    return rhoa ~= nil and not rhoa:isTargetable() and me ~= nil and me:hasBuff("on_rhoa_mount")
end

function SummonRhoaMountSkillHandler:isMountingAction()
    local me = Poe.getLocalPlayer()
    local name = me and me:getCurrentActionName()
    return name ~= nil and tostring(name):lower():find("mount", 1, true) ~= nil
end

function SummonRhoaMountSkillHandler:willNotInterruptActions()
    local me = Poe.getLocalPlayer()
    local name = me and me:getCurrentActionName()
    if name == nil then return true end
    name = tostring(name):lower()
    return name:find("mount", 1, true) ~= nil or name:find("move", 1, true) ~= nil
end

function SummonRhoaMountSkillHandler:isDangerous(rhoa)
    local pLoc = Poe.getLocalPlayer():getLocation()
    if Poe.isInDanger(pLoc) then return true end
    if self.settings.superSafeMounting then
        for angle = 0, 330, 30 do
            local loc = Poe.Loc(pLoc.X + math.cos(math.rad(angle)) * 30, pLoc.Y + math.sin(math.rad(angle)) * 30)
            if not Poe.isSegmentSafe(pLoc, loc) then return true end
        end
    end
    local rhoaLoc = rhoa:getLocation()
    if Poe.isInDanger(rhoaLoc) then return true end
    return not Poe.isSegmentSafe(pLoc, rhoaLoc)
end

function SummonRhoaMountSkillHandler:enoughSpirit()
    return self:getStat("spirit_reservation") <= Poe.getLocalPlayer():getSpirit()
end

function SummonRhoaMountSkillHandler:canUse(target)
    if Poe.isHideout() then return false, "in hideout" end
    local ok, why = self:baseCanUse(target, { cost = false, conditions = false })
    if not ok then return false, why end
    local rhoa = SummonRhoaMountSkillHandler.GetRhoa()
    if self.settings.autoDismount and rhoa ~= nil and not rhoa:isTargetable() then
        if Poe.getLocalPlayer():getStunPercentage() > self.settings.autoDismountPercentage then return true, nil end
    end
    if self.settings.autoDismountOnTarget and target ~= nil and target:getRarity() >= self.settings.autoDismountOnTargetRarity then
        if rhoa ~= nil and not rhoa:isTargetable() then return true, nil end
        if not self:isAuraActive() then
            if not self:enoughSpirit() then return false, "not enough spirit" end
            return true, nil
        end
        return false, "rarity >= auto dismount rarity, already dismounted"
    end
    local cok, cwhy = self:checkConditions(target)
    if not cok then return false, "condition failed (" .. tostring(cwhy) .. ")" end
    if not self:isAuraActive() then
        if not self:enoughSpirit() then return false, "not enough spirit" end
        return true, nil
    end
    if self.settings.onlyOutOfCombat and target ~= nil then return false, "in combat" end
    if rhoa == nil then return false, "no Rhoa mount found" end
    if not rhoa:isTargetable() then return false, "already mounted" end
    if not self:isInRange(rhoa, 40, true, false) then return false, "Rhoa mount too far away" end
    if not self:willNotInterruptActions() then return false, "would interrupt action" end
    if self:isDangerous(rhoa) then return false, "mounting is dangerous" end
    return true, nil
end

function SummonRhoaMountSkillHandler:shouldPreventMovement()
    local rhoa = SummonRhoaMountSkillHandler.GetRhoa()
    if rhoa == nil or not rhoa:isTargetable() then return false end
    if self:isDangerous(rhoa) then return false end
    if self.lastUseTick > self.lastExecuteTick and Poe.now() - self.lastUseTick < 1000 then return true end
    return self:isMountingAction()
end

function SummonRhoaMountSkillHandler:use(target, location)
    if not self:isAuraActive() then
        self:useAuraAction(true)
        return
    end
    local rhoa = SummonRhoaMountSkillHandler.GetRhoa()
    if rhoa == nil then return end
    if not rhoa:isTargetable() then
        self:useAuraAction(false)
        return
    end
    if self:isMountingAction() then return end
    if self:interact(rhoa) then self:onUse() end
end

return SummonRhoaMountSkillHandler
