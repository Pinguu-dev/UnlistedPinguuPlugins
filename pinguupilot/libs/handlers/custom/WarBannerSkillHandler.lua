local SkillHandler = require("handler")
local State = require("handlers.custom.evistate")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local PENDING_MS = 1100

local H = SkillHandler:extend()

H.shortName = "[S] War Banner"
H.description = "Places the banner at your feet when its Glory is full and the target is rare enough. Waits for Engage and Eviscerate. It only places the banner and leaves the reservation alone."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "war_banner"
end)

H.settings = {
    minRarity = ERarity.White,
}

H.settingLabels = { minRarity = "Min rarity of the target" }

local function row_key(row)
    return row.skill_key or row.instance_id or 0
end

local function placement_row(self)
    return Poe.cached("banner_row:" .. tostring(self.item.uid), function()
        local best, score = nil, -1
        for _, row in ipairs(Poe.getSkills()) do
            local key = row_key(row)
            if row.id == self.item.id and key ~= 0 then
                local stats = Poe.cached("stats:" .. tostring(key), function() return core.skill_book.get_skill_stats(key) end)
                if stats and (Poe.read_stat(stats, "skill_is_persistent") or 0) == 0 then
                    local value = (key == self._rowKey and 4 or 0) + (row.weapon_ok ~= false and 2 or 0) + (key % 4 == self._rowKey % 4 and 1 or 0)
                    if value > score then best, score = row, value end
                end
            end
        end
        return best
    end)
end

function H:setup()
    self._rowKey = 0
end

function H:onPulse()
    self._rowKey = self.skillId or 0
    local row = placement_row(self)
    if row then self.skillId = row_key(row) end
end

function H:getSkillObject()
    return placement_row(self)
end

function H:calculateAnimationDuration()
    local duration = SkillHandler.calculateAnimationDuration(self)
    if duration > 0 or self:getStat("skill_is_instant") ~= 0 then return duration end
    local speed = 1 + self:getPlayerStat("virtual_action_speed_+%") / 100
    if speed <= 0 then return 0 end
    return self:getStat("non_spell_cast_duration_ms") / speed
end

local function glory(self)
    local g = core.skill_book.get_glory(self.skillId)
    local need = g and g.required or 0
    if need <= 0 then need = self:getStat("virtual_amount_of_glory_required") end
    return g and g.amount or 0, need
end

local function survival(evis)
    if evis:escaping() then return true end
    if evis.settings.survival == false then return false end
    local me = Poe.getLocalPlayer()
    local life = me.vitals.life or {}
    local usable, shield = (life.max or 0) - (life.reserved or 0), me:getMaxEs()
    if usable <= 0 then return false end
    local pool = 100 * (me:getHp() + me:getEs()) / (usable + shield)
    return math.min(pool, 100 * me:getHp() / usable) < 70
end

local function combo_pending()
    local engage = State.find("[S] Engage")
    local evis = engage and State.find("[S] Eviscerate")
    if not evis then return false end
    if engage._attempt or State.engageActive(engage) then return true end
    return State.charges() >= State.need(evis, engage)
end

local function requested(self)
    if self.lastUseTick <= 0 then return false end
    local since = Poe.now() - self.lastUseTick
    return since < self:calculateAnimationDuration() or self.lastExecuteTick < self.lastUseTick and since < PENDING_MS
end

function H:canUse(target)
    local _, paused = State.combatTime()
    if paused or State.busy() then return false, "combat held" end
    if not target or not target:isAlive() or not target:isAttackable() then return false, "no enemy" end
    if target:getRarity() < (self.settings.minRarity or ERarity.White) then return false, "target rarity too low" end
    if not Poe.getLocalPlayer() then return false, "no live player" end
    if not self:getSkillObject() then return false, "no banner placement skill" end
    if State.engageActive(self) or requested(self) or not self.runner.ready(self) then return false, "awaiting readiness" end
    local have, need = glory(self)
    if need <= 0 or have < need then return false, "not enough glory" end
    local evis = State.find("[S] Eviscerate")
    if evis and survival(evis) then return false, "survival" end
    if combo_pending() then return false, "waiting for combo" end
    return self:baseCanUse(target)
end

function H:use(target, location)
    local me = Poe.getLocalPlayer()
    if not me then return end
    if self.runner.cast(self, "self", nil, nil) or self.runner.cast(self, nil, me:getLocation(), nil) then self:onUse() end
end

function H:debugText()
    local have, need = glory(self)
    return ("Glory %d/%d"):format(have, need)
end

return H
