local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local ZOMBIE_AO = "Metadata/Monsters/Zombies/PlayerSummoned/ZombiePlayerSummoned.ao"

local RaiseZombieSkillHandler = SkillHandler:extend()

RaiseZombieSkillHandler.shortName = "Raise Zombie"
RaiseZombieSkillHandler.description = "Raises zombies from corpses (or with power charges) until the limit is reached."

RaiseZombieSkillHandler:setCanHandle(function(info)
    return info.id == "raise_zombie"
end)

RaiseZombieSkillHandler.settings = {
    range = 80,
    canFly = true,
    summonCount = 20,
    summonCountAuto = true,
}

function RaiseZombieSkillHandler:onPulse()
    if self.settings.summonCountAuto then
        local n = self:getStat("number_of_zombies_allowed")
        if n > 0 then self.settings.summonCount = n end
    end
end

function RaiseZombieSkillHandler:getZombies()
    local out = {}
    local me = Poe.getLocalPlayer()
    for _, actor in ipairs(me and me:getDeployedObjects() or {}) do
        if actor:getAnimatedMetaPath() == ZOMBIE_AO then out[#out + 1] = actor end
    end
    return out
end

function RaiseZombieSkillHandler:getPowerCharges()
    local me = Poe.getLocalPlayer()
    return me and me:getBuffCharges("power_charge") or 0
end

function RaiseZombieSkillHandler:getTargetableCorpsePlayerRange()
    return self.settings.range
end

function RaiseZombieSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if #self:getZombies() >= self.settings.summonCount then return false, "enough zombies" end
    if self:getPowerCharges() <= 0 and self:getTargetableCorpse(target, nil) == nil then return false, "cannot summon zombies" end
    return true, nil
end

function RaiseZombieSkillHandler:use(target, location)
    if self:getPowerCharges() > 0 then return self:super():use(target, location) end
    local corpse = self:getTargetableCorpse(target, location)
    if corpse then self:super():use(corpse, nil) end
end

return RaiseZombieSkillHandler
