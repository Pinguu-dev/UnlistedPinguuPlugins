local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local BarrageSkillHandler = SkillHandler:extend()

BarrageSkillHandler.shortName = "Barrage"
BarrageSkillHandler.description = "Empowers with Barrage when a strong enough target is near and frenzy charges are up."

BarrageSkillHandler:setCanHandle(function(info)
    return info.id == "empower_barrage"
end)

BarrageSkillHandler.settings = {
    requireTarget = true,
    minTargetRarity = ERarity.Rare,
    requireFrenzyCharges = true,
    minFrenzyCharges = 3,
}

function BarrageSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local me = Poe.getLocalPlayer()
    if me and me:hasBuff("empower_barrage_visual") then return false, "already have buff" end
    if self.settings.requireTarget then
        if target == nil then return false, "no target" end
        if target:getRarity() < self.settings.minTargetRarity then return false, "target rarity too low" end
    end
    if self.settings.requireFrenzyCharges and not self:hasFrenzyCharges() then return false, "not enough frenzy charges" end
    local area = core.object_manager.get_current_area()
    if area and area:is_hideout() then return false, "in hideout" end
    return true, nil
end

function BarrageSkillHandler:hasFrenzyCharges()
    local me = Poe.getLocalPlayer()
    if not me then return false end
    if me:getBuffCharges("frenzy_charge") >= self.settings.minFrenzyCharges then return true end
    return me:getFrenzyCharges() >= self.settings.minFrenzyCharges
end

function BarrageSkillHandler:use(target, location)
    return self:super():use(nil, nil)
end

return BarrageSkillHandler
