local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local NORMAL_COMBO = 2

local PrimalStrikeSkillHandler = SkillHandler:extend()

PrimalStrikeSkillHandler.shortName = "Primal Strike"
PrimalStrikeSkillHandler.description = "Any Shocked: strikes shocked enemies and keeps repeating the final strike. Target: strikes the target (optionally only when shocked)."

PrimalStrikeSkillHandler:setCanHandle(function(info)
    return info.id == "primal_strike"
end)

PrimalStrikeSkillHandler.settings = {
    range = 25,
    canFly = true,
    requireShocked = true,
    mode = "Any Shocked",
}
PrimalStrikeSkillHandler.settingOptions = {
    mode = { "Target", "Any Shocked" },
}

function PrimalStrikeSkillHandler:setup()
    self.prevStrikeCombo = 0
end

local function strike_index()
    local me = Poe.getLocalPlayer()
    local a = me and me.e:get_action_state()
    return a and a.strike_index
end

function PrimalStrikeSkillHandler:onSkillExecute()
    self:super():onSkillExecute()
    local combo = strike_index()
    if combo == nil then return end
    if combo == NORMAL_COMBO and self.prevStrikeCombo >= NORMAL_COMBO then
        self.prevStrikeCombo = self.prevStrikeCombo + 1
    else
        self.prevStrikeCombo = combo
    end
end

function PrimalStrikeSkillHandler:getComboLimit()
    return NORMAL_COMBO + self:getStat("repeat_last_step_of_combo_attack")
end

function PrimalStrikeSkillHandler:canRepeatFinalStrike()
    return self.prevStrikeCombo >= NORMAL_COMBO and self.prevStrikeCombo < self:getComboLimit()
end

function PrimalStrikeSkillHandler:isRepeatingFinalStrike()
    if not self:isCurrentAction() then return false end
    return strike_index() == NORMAL_COMBO and self.prevStrikeCombo >= NORMAL_COMBO
end

function PrimalStrikeSkillHandler:getShockedTarget()
    for _, actor in ipairs(Poe.getPotentialCombatTargets(self.settings.range)) do
        if actor:hasBuff("shocked") and self:isInRange(actor, self.settings.range, true, self.settings.canFly) then return actor end
    end
    return nil
end

function PrimalStrikeSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.mode == "Any Shocked" then
        if self:isRepeatingFinalStrike() then return true, nil end
        if not self:canRepeatFinalStrike() and self:getShockedTarget() == nil then return false, "no shocked target" end
        return true, nil
    end
    if target == nil then return false, "no target" end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    if self.settings.requireShocked and not target:hasBuff("shocked") then return false, "target not shocked" end
    return true, nil
end

function PrimalStrikeSkillHandler:use(target, location)
    if self.settings.mode == "Any Shocked" and not self:canRepeatFinalStrike() and not self:isRepeatingFinalStrike() then
        target = self:getShockedTarget() or target
    end
    return self:super():use(target, nil)
end

function PrimalStrikeSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, self.settings.canFly
end

return PrimalStrikeSkillHandler
