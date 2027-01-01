local SkillHandler = require("handler")
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local COUNTER = "display_num_empowered_attacks"

local H = SkillHandler:extend()

H.shortName = "[S] Infernal Cry"
H.description = "Empowers attacks when the target or another enemy inside the warcry radius is rare enough and in sight. Waits until the empowered attacks are used up. Prepares Sandblast after Shock and Awe when they are enabled."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "infernal_cry" and info.stat("skill_is_triggered") == 0
end)

H.settings = {
    minRarity = ERarity.White,
}

H.settingLabels = { minRarity = "Min rarity of an enemy in the radius" }

local function shout_radius(self)
    return self:getStat("active_skill_area_of_effect_radius") * 10 / Poe.CELL
end

local function own_keys(self)
    return Poe.cached("cry_keys:" .. tostring(self.item.id), function()
        local keys = {}
        for _, row in ipairs(Poe.getSkills()) do
            if row.id == self.item.id then keys[row.skill_key or row.instance_id or 0] = true end
        end
        return keys
    end)
end

local function exerts(self)
    local me = Poe.getLocalPlayer()
    if not me then return 0 end
    local keys, most = own_keys(self), 0
    for _, b in ipairs(me:getBuffs()) do
        local key = b.skill_key
        local unlinked = key == nil or key == 0
        if not unlinked and (key == self.skillId or keys[key]) or unlinked and b:getKey() == COUNTER then most = math.max(most, b:getCharges()) end
    end
    return most
end

function H:hasEmpowerment()
    return exerts(self) > 0
end

function H:calculateAnimationDuration()
    local duration = SkillHandler.calculateAnimationDuration(self)
    if duration > 0 or self:getStat("skill_is_instant") ~= 0 then return duration end
    local speed = 1 + self:getPlayerStat("virtual_action_speed_+%") / 100
    if speed <= 0 then return 0 end
    return self:getStat("non_spell_cast_duration_ms") / speed
end

function H:isCasting()
    if State.engageActive(self) then return true end
    return self._castUntil ~= nil and self._castArea == State.area() and (State.combatTime()) < self._castUntil
end

function H:onPulse()
    if not self._castUntil then return end
    State.combatTime()
    if State.engageActive(self) then
        self._castSeen = true
    elseif self._castSeen then
        self._castUntil = nil
    end
end

function H:onUse()
    SkillHandler.onUse(self)
    local duration = self:calculateAnimationDuration()
    self._castArea, self._castSeen = State.area(), false
    self._castUntil = duration > 0 and State.combatTime() + duration or nil
end

local function candidate(self, actor, radius)
    if not actor or not actor:isCurrentlyLiveObject() or not actor:isAttackable() then return false, "no enemy" end
    if actor:getRarity() < (self.settings.minRarity or ERarity.White) then return false, "target rarity too low" end
    if not self:isInRange(actor, radius, true, false) then return false, "target out of range" end
    return true, nil
end

function H:cryTarget(target, radius)
    local ok, why = candidate(self, target, radius)
    if ok then return target, nil end
    for _, actor in ipairs(S.targets(radius + 20)) do
        if (not target or actor:getActorId() ~= target:getActorId()) and candidate(self, actor, radius) then return actor, nil end
    end
    return nil, why or "no enemy"
end

function H:comboBlock()
    local disk = State.find("[S] Sandblast")
    if not disk or disk:isUp() then return nil end
    if not disk:hasGlory() then return "waiting for Sandblast Glory" end
    local shock = State.find("[S] Shock and Awe")
    if shock and not shock:isUp() then return "waiting for Shock and Awe" end
    return nil
end

function H:canUse(target)
    if self:isCasting() then return false, "cry_active" end
    local ready, why = State.buffReady(self)
    if not ready then return false, why end
    why = self:comboBlock()
    if why then return false, why end
    if self._castUntil then
        self._castUntil = nil
        if self._castArea == State.area() and self.lastExecuteTick < self.lastUseTick then return false, "cry unconfirmed" end
    end
    if self:hasEmpowerment() then return false, "empowerment remains" end
    local radius = shout_radius(self)
    if radius <= 0 then return false, "warcry radius unavailable" end
    local env = self.runner.chain and self.runner.chain.env
    local walk = env and env.walk_left and env.walk_left(self) or 0
    if walk > 0 then return false, ("walk %d more cells"):format(math.ceil(walk)) end
    local ok, reason = self:baseCanUse(target)
    if not ok then return false, reason end
    local enemy, missing = self:cryTarget(target, radius)
    if not enemy then return false, missing end
    return true, nil
end

function H:use(target, location)
    local ignored = self._aim == "self" and self.lastExecuteTick < self.lastUseTick
    if target and ignored then
        self._aim = "target"
        SkillHandler.use(self, target, nil)
    else
        self._aim = "self"
        self:useOnSelf()
    end
end

function H:debugText()
    return ("Empowered attacks left %d | radius %.0f"):format(exerts(self), shout_radius(self))
end

return H
