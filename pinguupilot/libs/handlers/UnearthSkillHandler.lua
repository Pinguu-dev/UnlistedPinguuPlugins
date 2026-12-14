local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local BONE_CONSTRUCT_AO = "Metadata/Monsters/PitifulFabrications/PlayerSummoned/BoneConstructPlayerSummoned.ao"

local UnearthSkillHandler = SkillHandler:extend()

UnearthSkillHandler.shortName = "Unearth"
UnearthSkillHandler.description = "Uses Unearth on corpses to keep bone constructs up, and/or offensively on the target."

UnearthSkillHandler:setCanHandle(function(info)
    return info.id == "bone_cone"
end)

UnearthSkillHandler.settings = {
    range = 60,
    canFly = true,
    useOffensively = false,
    useSummons = true,
    summonCount = 20,
    summonCountAuto = true,
}

function UnearthSkillHandler:onPulse()
    if self.settings.summonCountAuto then
        local n = self:getStat("number_of_skeletal_constructs_allowed")
        if n > 0 then self.settings.summonCount = n end
    end
end

function UnearthSkillHandler:getBoneConstructs()
    local out = {}
    local me = Poe.getLocalPlayer()
    for _, actor in ipairs(me and me:getDeployedObjects() or {}) do
        if actor:getAnimatedMetaPath() == BONE_CONSTRUCT_AO then out[#out + 1] = actor end
    end
    return out
end

function UnearthSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.useOffensively and target ~= nil and self:isInRange(target, self.settings.range, true, self.settings.canFly) then
        return true, "offensively"
    end
    if self.settings.useSummons and #self:getBoneConstructs() < self.settings.summonCount and self:getTargetableCorpse(target, nil) ~= nil then
        return true, "need summons"
    end
    return false, "no corpse or target"
end

function UnearthSkillHandler:use(target, location)
    if self.settings.useSummons and #self:getBoneConstructs() < self.settings.summonCount then
        local corpse = self:getTargetableCorpse(target, location)
        if corpse ~= nil then
            self:useAt(corpse:getLocation())
            return
        end
    end
    if self.settings.useOffensively and target ~= nil and self:isInRange(target, self.settings.range, true, self.settings.canFly) then
        self:useAt(target:getLocation())
    end
end

return UnearthSkillHandler
