local SkillHandler = require("handler")
local ERarity = SkillHandler.ERarity

local SnipersMarkSkillHandler = SkillHandler:extend()

SnipersMarkSkillHandler.shortName = "Sniper's Mark"
SnipersMarkSkillHandler.description = "Marks targets of at least the minimum rarity that are not marked yet."

SnipersMarkSkillHandler:setCanHandle(function(info)
    return info.id == "snipers_mark"
end)

SnipersMarkSkillHandler.settings = {
    range = 80,
    minRarity = ERarity.Rare,
}

function SnipersMarkSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target:hasBuff("snipers_mark") then return false, "target already marked" end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target out of range" end
    if target:getRarity() < self.settings.minRarity then return false, "target rarity too low" end
    return true, nil
end

function SnipersMarkSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, true
end

return SnipersMarkSkillHandler
