local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local MAX_WHIRLWIND_STAGES = 3
local COLLAPSE_RADIUS_BUFFER = 2
local WHIRLING_SLASH_AOS = {
    "Metadata/Effects/Spells/spear_whirlingslash/whirlingSlash_AoE.ao",
    "Metadata/Effects/Microtransactions/Spells/spear_whirlingslash_voodoo/whirlingSlash_AoE.ao",
}
local STAGE_PATTERN = "^whirlingSlash_(%d+)$"

local WhirlingSlashSkillHandler = SkillHandler:extend()

WhirlingSlashSkillHandler.shortName = "Whirling Slash"
WhirlingSlashSkillHandler.description = "Uses Whirling Slash on a target in range. Also tracks whirlwind stages for Twister."

WhirlingSlashSkillHandler:setCanHandle(function(info)
    return info.id == "whirling_slash"
end)

WhirlingSlashSkillHandler.settings = {
    range = 30,
    requireTarget = true,
}

function WhirlingSlashSkillHandler.GetMaximumWhirlwindStages()
    return MAX_WHIRLWIND_STAGES
end

function WhirlingSlashSkillHandler.HasWhirlingSlashSkill()
    return Poe.findSkill("whirling_slash") ~= nil
end

function WhirlingSlashSkillHandler.GetWhirlwindRadius(stages)
    if stages <= 0 then return 0 end
    local base = Poe.skillStat("whirling_slash", "active_skill_area_of_effect_radius")
    local per = Poe.skillStat("whirling_slash", "whirlwind_radius_+_per_additional_stage")
    return base + (math.min(stages, MAX_WHIRLWIND_STAGES) - 1) * per
end

local function actorStages(whirlwind)
    local anim = whirlwind.e:get_animation()
    local name = anim and anim.name or ""
    return tonumber(name:match(STAGE_PATTERN)) or 0
end

function WhirlingSlashSkillHandler.GetAvailableStages()
    if not WhirlingSlashSkillHandler.HasWhirlingSlashSkill() then return 0 end
    return Poe.cached("whirlwind_stages", function()
        local radius = WhirlingSlashSkillHandler.GetWhirlwindRadius(MAX_WHIRLWIND_STAGES) + COLLAPSE_RADIUS_BUFFER
        local stages = 0
        for _, ao in ipairs(WHIRLING_SLASH_AOS) do
            for _, w in ipairs(Poe.getActorsByAnimatedMetaPath(ao)) do
                if w:isCurrentlyLiveObject() and w:getDistanceToPlayer() <= radius then
                    stages = math.max(stages, actorStages(w))
                end
            end
        end
        return stages
    end) or 0
end

function WhirlingSlashSkillHandler.HasLiveWhirlwindActor()
    return WhirlingSlashSkillHandler.GetAvailableStages() > 0
end

function WhirlingSlashSkillHandler.HasWhirlwindStages(required)
    return WhirlingSlashSkillHandler.GetAvailableStages() >= required
end

function WhirlingSlashSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.requireTarget then
        if target == nil then return false, "no target" end
        if not self:isInRange(target, self.settings.range, true, false) then return false, "target out of range" end
    end
    return true, nil
end

function WhirlingSlashSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, false
end

function WhirlingSlashSkillHandler:getActionFlag()
    return 0x0400
end

return WhirlingSlashSkillHandler
