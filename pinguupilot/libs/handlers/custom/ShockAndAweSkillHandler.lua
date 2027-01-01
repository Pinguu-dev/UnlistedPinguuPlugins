local SkillHandler = require("handler")
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")
local Poe = SkillHandler.Poe

local BUFF = "fulgurating_strikes"

local H = SkillHandler:extend()

H.shortName = "[S] Shock and Awe"
H.description = "Used at full Glory when its buff is down. Works alone or prepares Sandblast, and needs no enemy nearby."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "shock_and_awe"
end)

H.settings = {
    refreshDuringDisk = true,
    travelEnabled = true,
}

H.settingLabels = {
    refreshDuringDisk = "Also renew while Sandblast is up",
    travelEnabled = "Also cast while travelling",
}

function H:setup()
    self._casts = 0
end

function H:isUp()
    return S.playerBuff(BUFF) or (self:isAssociatedBuffActive())
end

function H:hasGlory()
    local g = core.skill_book.get_glory(self.skillId)
    local need = g and g.required or 0
    if need <= 0 then need = self:getStat("virtual_amount_of_glory_required") end
    return need > 0 and g ~= nil and (g.amount or 0) >= need
end

function H:comboBlock()
    local disk = State.find("[S] Sandblast")
    if not disk then return nil end
    if disk:isUp() then
        if self.settings.refreshDuringDisk ~= false then return nil end
        return "waiting for the end of Sandblast"
    end
    if disk:hasGlory() then return nil end
    return "waiting for Sandblast Glory"
end

function H:canUse(target)
    local ready, why = State.buffReady(self)
    if not ready then return false, why end
    if self:isUp() then return false, "buff up" end
    if not self:hasGlory() then return false, "glory" end
    why = self:comboBlock()
    if why then return false, why end
    return self:baseCanUse(nil)
end

function H:onUse()
    SkillHandler.onUse(self)
    self._casts += 1
    self._setupArea, self._setupAt, self._setupDuration = State.area(), State.combatTime(), self:calculateAnimationDuration()
end

function H:use(target, location)
    local before = self._casts
    local me = Poe.getLocalPlayer()
    if not me then return false end
    local ignored = self._aim == "ground" and self.lastExecuteTick < self.lastUseTick
    if target and ignored then
        self._aim = "target"
        SkillHandler.use(self, target, nil)
    else
        self._aim = "ground"
        self:useAt(me:getLocation())
    end
    return self._casts ~= before
end

function H:travel(destination, locations, costs)
    if self.settings.travelEnabled == false then return false end
    local chain = self.runner.chain
    if chain and (chain.run or chain:members()) then return false end
    if not self:canUse(nil) then return false end
    return self:use(nil)
end

function H:getActionFlag()
    return 0x0401
end

function H:debugText()
    return ("Glory %d | buff %s | %s"):format(self:getGlory(), self:isUp() and "up" or "down", self:comboBlock() or "free to cast")
end

return H
