local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local FollowerBlinkSkillHandler = SkillHandler:extend()

FollowerBlinkSkillHandler.shortName = "Follower Blink"
FollowerBlinkSkillHandler.description = "For a follower: spams Blink onto the leader (by character name)."

FollowerBlinkSkillHandler.settings = {
    range = 50,
    canFly = true,
    leaderName = "",
}

function FollowerBlinkSkillHandler:getLeader()
    if self.settings.leaderName == "" then return nil end
    for _, e in ipairs(core.object_manager.get_entities{ kind = "player" } or {}) do
        if e:get_name() == self.settings.leaderName then return Poe.wrap(e) end
    end
    return nil
end

function FollowerBlinkSkillHandler:canUse(target)
    local leader = self:getLeader()
    if leader == nil then return false, "leader not found" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(leader, self.settings.range, true, self.settings.canFly) then return false, "leader out of range" end
    return true, nil
end

function FollowerBlinkSkillHandler:use(target, location)
    local leader = self:getLeader()
    if leader == nil then return end
    self:super():use(nil, leader:getLocation())
end

return FollowerBlinkSkillHandler
