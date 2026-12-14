local SkillHandler = require("handler")
local CrossbowAmmoSkillHandler = require("handlers.CrossbowAmmoSkillHandler")

local CrossbowSkillHandler = SkillHandler:extend()

CrossbowSkillHandler.shortName = "Crossbow"
CrossbowSkillHandler.description = "Crossbow skills: loads the matching ammo first, then fires."

CrossbowSkillHandler:setCanHandle(function(info)
    return info.has("skill_is_crossbow_skill")
end)

CrossbowSkillHandler.settings = {
    range = 60,
    canFly = true,
}

function CrossbowSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function CrossbowSkillHandler:getAmmoRow()
    for _, row in ipairs(CrossbowAmmoSkillHandler.ammoRows()) do
        if row.paired_skill_key == self.skillId or row.skill_key == self.skillId then return row end
    end
    return nil
end

function CrossbowSkillHandler:isAmmoLoaded()
    local row = self:getAmmoRow()
    if row == nil then return true end
    if row.selected_skill_key ~= nil then
        return row.selected_skill_key == row.skill_key and (row.live_current or row.current or 0) > 0
    end
    return row.loaded and (row.live_current or row.current or 0) > 0
end

function CrossbowSkillHandler:use(target, location)
    if not self:isAmmoLoaded() then
        local row = self:getAmmoRow()
        if row and row.skill_key then
            self:useSkillKey(row.skill_key, nil, nil)
            return
        end
    end
    self:super():use(target, location)
end

function CrossbowSkillHandler:shouldPreventMovement(target)
    if target == nil then return false end
    if self:isChannelingSkill() and self:isInRange(target, self.settings.range, true, self.settings.canFly) then
        return self:isCurrentAction()
    end
    return false
end

function CrossbowSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly ~= false
end

return CrossbowSkillHandler
