local SkillHandler = require("handler")

local CrossbowAmmoSkillHandler = SkillHandler:extend()

CrossbowAmmoSkillHandler.shortName = "Crossbow Ammo"
CrossbowAmmoSkillHandler.description = "Loads crossbow ammo. The Crossbow handler loads the right ammo by itself; use this only for advanced setups."

CrossbowAmmoSkillHandler:setCanHandle(function(info)
    return info.has("skill_is_crossbow_ammo_skill")
end)

CrossbowAmmoSkillHandler.settings = {
    forceLoad = false,
    reloadMaxWhenNoTarget = true,
}

function CrossbowAmmoSkillHandler.ammoRows()
    return core.skill_book.get_ammo() or {}
end

function CrossbowAmmoSkillHandler:getAmmoRow()
    for _, row in ipairs(CrossbowAmmoSkillHandler.ammoRows()) do
        if row.skill_key == self.skillId or row.instance_id == self.skillId then return row end
    end
    return nil
end

function CrossbowAmmoSkillHandler:isAmmoLoaded()
    local row = self:getAmmoRow()
    return row ~= nil and (row.selected_skill_key == self.skillId or (row.loaded and (row.live_current or row.current or 0) > 0))
end

function CrossbowAmmoSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.forceLoad and not self:isAmmoLoaded() then return true, "ammo not loaded" end
    if self.settings.reloadMaxWhenNoTarget and target == nil then
        local row = self:getAmmoRow()
        if row == nil then return false, "ammo row not found" end
        if (row.live_current or row.current or 0) < (row.live_max or row.max or 0) then return true, "reloading to max" end
    end
    return false, nil
end

function CrossbowAmmoSkillHandler:use(target, location)
    return self:super():use(nil, nil)
end

return CrossbowAmmoSkillHandler
