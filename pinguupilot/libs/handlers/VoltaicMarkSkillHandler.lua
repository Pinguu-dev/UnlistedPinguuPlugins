local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local VoltaicMarkSkillHandler = SkillHandler:extend()

VoltaicMarkSkillHandler.shortName = "Voltaic Mark"
VoltaicMarkSkillHandler.description = "Marks targets of at least the minimum rarity that are not marked yet."

VoltaicMarkSkillHandler:setCanHandle(function(info)
    return info.id == "voltaic_mark"
end)

VoltaicMarkSkillHandler.settings = {
    range = 80,
    minRarity = ERarity.Rare,
}

function VoltaicMarkSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local me = Poe.getLocalPlayer()
    if me and me:hasBuff("voltaic_mark_damage_buff") then return false, "player has buff" end
    if target:hasBuff("voltaic_mark") then return false, "target already marked" end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target out of range" end
    if target:getRarity() < self.settings.minRarity then return false, "target rarity too low" end
    return true, nil
end

function VoltaicMarkSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, true
end

return VoltaicMarkSkillHandler
