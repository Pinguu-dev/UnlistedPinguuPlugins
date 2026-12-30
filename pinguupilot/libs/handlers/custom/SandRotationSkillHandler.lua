local SkillHandler = require("handler")
local H = SkillHandler:extend()
H.shortName = "Sand build / live ready"
H.description = "Live client readiness, actual charges and Glory; aimed Cyclone and Sand Scour, self-cast Cry and Sandblast."
H.settings = { range = 55 }
local IDS = { snipers_mark=true, cyclone=true, ancestral_cry=true, sandblast=true, channelled_sand_scour=true, rending_dash=true }
local SELF = { ancestral_cry=true, sandblast=true }
H:setCanHandle(function(info) return IDS[info.id] == true end)
function H:canUse(target)
    local free=self.item.id=="channelled_sand_scour" or SELF[self.item.id]
    if not target and not free then return false, "no target" end
    local ok, why = self:baseCanUse(target, {cooldown=false, glory=false, cost=false})
    if not ok then return false, why end
    local spin=self.item.id=="cyclone" and self.runner.sand_approach and self.runner.sand_approach()
    if target and not SELF[self.item.id] and not self:isInRange(target, self.settings.range, not spin, true) then return false, "target out of range" end
    if self.item.id == "snipers_mark" and target:hasBuff("snipers_mark") then return false, "already marked" end
    return self.runner.live_ready(self)
end
function H:getCurrentMaxSkillDistance() return self.settings.range, true end
function H:isChannelingSkill() return self.item.id == "cyclone" end
function H:getActionFlag()
    if SELF[self.item.id] or self.item.id == "cyclone" or self.item.id == "rending_dash" then return 0x0400 end
    return 0x0441
end
function H:use(target, location)
    if SELF[self.item.id] then self:useOnSelf()
    elseif self.item.id == "cyclone" or self.item.id == "channelled_sand_scour" then
        local at=target and target:getLocation() or location
        if at then self:useAt(at) end
    else self:super():use(target, location) end
end
return H
