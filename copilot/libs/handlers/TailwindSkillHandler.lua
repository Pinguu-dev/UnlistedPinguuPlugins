local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local TailwindSkillHandler = SkillHandler:extend()

TailwindSkillHandler.shortName = "Tailwind"
TailwindSkillHandler.description = "Uses the chosen skill to keep Tailwind stacks up (pick it manually for the skill that grants Tailwind)."

TailwindSkillHandler:setCanHandle(function(info)
    return false
end)

TailwindSkillHandler.settings = {
    stacks = 10,
    refreshDuration = 2.0,
    disableInHideout = true,
}

function TailwindSkillHandler:getTailwindCount()
    local me = Poe.getLocalPlayer()
    local count = 0
    for _, buff in ipairs(me and me:getBuffs() or {}) do
        if buff:getKey() == "tailwind" and buff:getTimeLeft() >= self.settings.refreshDuration then count = count + 1 end
    end
    return count
end

function TailwindSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:getTailwindCount() >= self.settings.stacks then return false, "enough stacks" end
    if self.settings.disableInHideout and Poe.isHideout() then return false, "in hideout" end
    return true, nil
end

function TailwindSkillHandler:getCurrentMaxSkillDistance()
    return 0, true
end

return TailwindSkillHandler
