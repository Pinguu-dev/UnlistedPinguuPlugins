local SkillHandler = require("handler")
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")
local Cry = require("handlers.custom.InfernalCrySkillHandler")
local Shock = require("handlers.custom.ShockAndAweSkillHandler")
local Poe = SkillHandler.Poe

local BUFF = "sand_vortex"
local CONFIRM_MIN_MS, CONFIRM_MAX_MS, CONFIRM_SETTLE_MS = 1500, 5000, 750

local H = SkillHandler:extend()

H.shortName = "[S] Sandblast"
H.description = "Used when its Glory is full and the disk is not up. With Infernal Cry or Shock and Awe in the same rotation it waits until all of them are ready, then uses Infernal Cry, Shock and Awe and Sandblast in a row. Their place in the list does not matter. Can also be cast while travelling, once the buffs of the enabled setup skills are up."

H:setCanHandle(function(info)
    return info.id == "sandblast"
end)

H.settings = {
    range = 100,
    setupFirst = true,
    renewBelow = 3,
    requireEnemy = true,
    requireSetup = false,
    travelEnabled = false,
    confirmDisk = false,
}

H.settingLabels = {
    setupFirst = "Infernal Cry and Shock and Awe first",
    renewBelow = "Renew when less than (s) are left",
    range = "Enemy within",
    requireEnemy = "Only with an enemy in range",
    requireSetup = "Wait until the setup buffs are up",
    travelEnabled = "Also cast while travelling",
    confirmDisk = "Wait for the disk before casting again",
}

local function left()
    local me = Poe.getLocalPlayer()
    if not me or not me:hasBuff(BUFF) then return 0 end
    return me:getBuffTimeLeft(BUFF) or 0
end

local function held(self)
    local _, paused = State.combatTime()
    if paused or State.busy() then return "combat held" end
    local evis = State.find("[S] Eviscerate")
    if evis and evis:escaping() then return "survival move" end
    local engage = State.find("[S] Engage")
    if engage and State.engageActive(engage) then return "Engage active" end
    local block, id = State.buffCast()
    if block and id ~= self.skillId then return block end
    return nil
end

function H:setup()
    self._casts = 0
end

function H:isUp()
    return left() > (self.settings.renewBelow or 0)
end

function H:hasGlory()
    local g = core.skill_book.get_glory(self.skillId)
    local need = g and g.required or 0
    if need <= 0 then need = self:getStat("virtual_amount_of_glory_required") end
    return need > 0 and g ~= nil and (g.amount or 0) >= need
end

function H:setupMissing()
    local chain = self.runner.chain
    local members = chain and chain:members()
    local shock = members and members.shock and members.shock.inst or State.find(Shock.shortName)
    local cry = members and members.cry and members.cry.inst or State.find(Cry.shortName)
    if shock and not Shock.isUp(shock) then return "waiting for Shock and Awe" end
    if cry and not Cry.hasEmpowerment(cry) then return "waiting for Infernal Cry" end
    return nil
end

function H:onUse()
    SkillHandler.onUse(self)
    self._casts += 1
    if self.settings.confirmDisk ~= true then return end
    local now = State.combatTime()
    local window = math.min(CONFIRM_MAX_MS, math.max(CONFIRM_MIN_MS, self:calculateAnimationDuration() + CONFIRM_SETTLE_MS))
    self._request = { at = now, area = State.area(), window = window, left = left() }
end

function H:observeRequest()
    local r = self._request
    if not r then return end
    local now, paused = State.combatTime()
    if self.settings.confirmDisk ~= true or r.area ~= State.area() or left() > r.left + 0.5 then
        self._request = nil
        return
    end
    if paused then return end
    if not r.executed and self.lastExecuteTick >= self.lastUseTick then r.executed = now end
    if self:isCurrentAction() then
        r.active = now
        return
    end
    if now - r.at >= r.window and now - math.max(r.at, r.executed or 0, r.active or 0) >= CONFIRM_SETTLE_MS then self._request = nil end
end

function H:onPulse()
    self:observeRequest()
end

function H:canUse(target)
    if self:isUp() then return false, "sandblast up" end
    local why = held(self)
    if why then return false, why end
    if self._request then return false, "waiting for the disk" end
    if self.settings.requireSetup == true then
        why = self:setupMissing()
        if why then return false, why end
    end
    if self.settings.requireEnemy ~= false and not S.enemyInRange(self, self.settings.range) then return false, "no enemy in range" end
    local ok, reason = self:baseCanUse(nil)
    if not ok then return false, reason end
    return true, nil
end

function H:use(target, location)
    local before = self._casts
    self:useOnSelf()
    return self._casts ~= before
end

function H:travel(destination, locations, costs)
    if self.settings.travelEnabled ~= true then return false end
    local chain = self.runner.chain
    if chain and chain.run or not self:hasGlory() or self:setupMissing() then return false end
    if not self:canUse(nil) then return false end
    return self:use(nil)
end

function H:getActionFlag()
    return 0x0401
end

function H:debugText()
    return ("Glory %d | Sandblast %.0f s left"):format(self:getGlory(), left())
end

return H
