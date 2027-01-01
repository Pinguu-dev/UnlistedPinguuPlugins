local Poe = require("poe")

local SkillHandler = {}
SkillHandler.__index = SkillHandler

SkillHandler.shortName = "Base"
SkillHandler.description = ""
SkillHandler.settings = {}
SkillHandler.settingLabels = {}
SkillHandler.canHandle = function(info) return false end

local function deepcopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = deepcopy(x) end
    return out
end

local function complete(a, b)
    for k, v in pairs(b) do
        if type(a[k]) ~= type(v) then
            a[k] = deepcopy(v)
        elseif type(v) == "table" then
            complete(a[k], v)
        end
    end
    return a
end

function SkillHandler:extend()
    local cls = setmetatable({}, { __index = self })
    cls.__index = cls
    cls.parent = self
    return cls
end

function SkillHandler:setCanHandle(fn)
    self.canHandle = fn
end

function SkillHandler:new(item, runner)
    local o = setmetatable({}, self)
    o.item = item
    o.config = item
    o.runner = runner
    item.settings = item.settings or {}
    complete(item.settings, self.settings or {})
    o.settings = item.settings
    o.skillId = 0
    o.lastUseTick = 0
    o.lastExecuteTick = 0
    o.prevExecuteTick = 0
    o.nextActionInitiatedByThis = false
    o.thisActionInitiatedByThis = false
    o:setup()
    return o
end

function SkillHandler:setup()
end

function SkillHandler:super()
    local me = self
    return setmetatable({}, {
        __index = function(_, k)
            local f = SkillHandler[k]
            if type(f) == "function" then
                return function(_, ...) return f(me, ...) end
            end
            return f
        end,
    })
end

function SkillHandler:getSkillObject()
    return self.runner.row(self)
end

function SkillHandler:getActiveSkillId()
    return self.item.id
end

function SkillHandler:getDisplayedName()
    return self.item.name
end

function SkillHandler:getWeaponSlot()
    local set = Poe.activeWeaponSet()
    if set == 1 or set == 2 then return set end
    return (self.skillId or 0) % 2 == 0 and 1 or 2
end

function SkillHandler:getStats()
    local key = self.skillId
    if not key or key == 0 then return nil end
    return Poe.cached("stats:" .. tostring(key), function()
        return core.skill_book.get_skill_stats(key)
    end)
end

function SkillHandler:getStat(name)
    local v = Poe.read_stat(self:getStats(), name)
    return type(v) == "number" and v or 0
end

function SkillHandler:hasStat(name)
    return Poe.read_stat(self:getStats(), name) ~= nil
end

function SkillHandler:getPlayerStat(name)
    local me = Poe.getLocalPlayer()
    return me and me:getStatValue(name) or 0
end

function SkillHandler:getSkillTypes()
    local row = self:getSkillObject()
    local map = {}
    for _, t in ipairs((row and row.types) or {}) do map[t] = true end
    return map
end

function SkillHandler:hasActiveSkillType(name)
    return self:getSkillTypes()[name] == true
end

function SkillHandler:isChannelingSkill()
    return self:getStat("skill_is_channelled") ~= 0 or self.item.forceChannelling == true or self:hasActiveSkillType("Channel")
end

function SkillHandler:isCurrentAction()
    return self.runner.is_current(self)
end

function SkillHandler:getRage()
    return self:getPlayerStat("current_rage")
end

function SkillHandler:getComboCount()
    local c = core.skill_book.get_combo(self.skillId)
    return c and c.stacks or 0
end

function SkillHandler:getGlory()
    local g = core.skill_book.get_glory(self.skillId)
    return g and g.amount or 0
end

function SkillHandler:getAssociatedBuffs()
    local me = Poe.getLocalPlayer()
    local out = {}
    if not me then return out end
    for _, b in ipairs(me:getBuffs()) do
        if b.skill_key == self.skillId then out[#out + 1] = b end
    end
    return out
end

local IGNORED_ASSOCIATED = {
    arcane_surge_mana_spent = true,
    lifetap_life_spent = true,
    anticipation = true,
    remove_righteous_charges_mana_spent = true,
}

function SkillHandler:isAssociatedBuffActive()
    for _, b in ipairs(self:getAssociatedBuffs()) do
        if not IGNORED_ASSOCIATED[b:getKey()] then return true, b:getKey() end
    end
    return false, nil
end

function SkillHandler:getInvocationUses()
    for _, b in ipairs(self:getAssociatedBuffs()) do
        if b:getKey() == "invocation_skill_ready" then return b:getCharges() end
    end
    return 0
end

function SkillHandler:reservationRow()
    for _, row in ipairs(core.spirit.get_reservations() or {}) do
        local key = self.skillId or 0
        if row.skill_instance_id == key or row.config_key == key or row.config_key == key - key % 65536 or row.skill_id == self.item.id then
            return row
        end
    end
    return nil
end

function SkillHandler:countUsedWithWeapon()
    local row = self:reservationRow()
    if not row then return 0 end
    if row.counts then return row.counts[self:getWeaponSlot()] or 0 end
    if self:getWeaponSlot() == 1 then return row.set1 and 1 or 0 end
    return row.set2 and 1 or 0
end

function SkillHandler:isAuraActive()
    local row = self:reservationRow()
    if not row then return false end
    if self:getWeaponSlot() == 1 and row.set1 ~= nil then return row.set1 == true end
    if self:getWeaponSlot() == 2 and row.set2 ~= nil then return row.set2 == true end
    return row.active == true
end

function SkillHandler:reservationPending()
    return self.reservationSentAt ~= nil and Poe.now() - self.reservationSentAt < 1500 and self.reservationSnapshot == self:reservationState()
end

function SkillHandler:reservationState()
    local row = self:reservationRow()
    if not row then return "none" end
    local counts = row.counts or {}
    return tostring(row.active) .. ":" .. tostring(row.set1) .. ":" .. tostring(row.set2) .. ":" .. tostring(counts[1]) .. ":" .. tostring(counts[2])
end

function SkillHandler:useAuraAction(state)
    self.reservationSnapshot = self:reservationState()
    self.reservationSentAt = Poe.now()
    local opts = {}
    if type(state) == "number" then
        opts.count = state
        opts.set = self:getWeaponSlot()
    else
        opts.enabled = state and true or false
    end
    local row = self:reservationRow()
    local ok, why = core.spirit.set_reservation((row and row.config_key) or self.skillId, opts)
    self.runner.note(self, ok and "reservation changed" or ("reservation refused: " .. tostring(why)))
    self:onUse()
    return ok ~= nil
end

function SkillHandler:getShapeshiftForm()
    local me = Poe.getLocalPlayer()
    return me and me:getShapeshiftForm()
end

function SkillHandler:isBearStanding()
    local form = self:getShapeshiftForm()
    if not form or not tostring(form):lower():find("bear") then return false end
    return self:getPlayerStat("is_in_bear_standing_stance_or_would_be") ~= 0
end

function SkillHandler:checkCost()
    local row = self:getSkillObject()
    if row == nil then return false, "skill not found" end
    if row.can_use == false then return false, row.reason or "cannot use" end
    return true, nil
end

function SkillHandler:isInRange(target, range, checkLineOfSight, isFlyable)
    if checkLineOfSight == nil then checkLineOfSight = true end
    if isFlyable == nil then isFlyable = true end
    local loc, size = target, 0
    if type(target) == "table" and target.getLocation then
        size = target:getObjectSize()
        loc = target:getLocation()
    end
    local me = Poe.getLocalPlayer()
    if not me then return false end
    local pLoc = me:getLocation()
    if range + size < pLoc:getDistanceXY(loc) then return false end
    if checkLineOfSight then
        local x, y = Poe.edge(pLoc.X, pLoc.Y, loc.X or loc.x, loc.Y or loc.y, size)
        if not Poe.hasLineOfSight(pLoc, Poe.Loc(x, y), isFlyable) then return false end
    end
    return true
end

function SkillHandler:meleeReach()
    if not self:hasActiveSkillType("Melee") then return nil end
    local far = self:getStat("main_hand_maximum_attack_distance")
    if far <= 0 then return nil end
    return far + self:getStat("melee_conditional_step_distance") * 0.4
end

function SkillHandler:getCurrentMaxSkillDistance()
    return 0, false
end

function SkillHandler:checkConditions(target)
    return self.runner.conditions_ok(self, target)
end

function SkillHandler:calculateAnimationDuration()
    local duration = math.max(self:getStat("attack_duration_ms"), self:getStat("spell_cast_duration_ms"))
    if duration <= 0 then return 0 end
    return duration / (1 + self:getPlayerStat("virtual_action_speed_+%") / 100)
end

local CHARGES = { { type = "SkillConsumesFrenzyChargesOnUse", name = "Frenzy" }, { type = "SkillConsumesPowerChargesOnUse", name = "Power" }, { type = "SkillConsumesEnduranceChargesOnUse", name = "Endurance" } }

function SkillHandler:missingCharge()
    local types = self:getSkillTypes()
    if not types.RequiresCharges then return nil end
    local me, missing = Poe.getLocalPlayer(), nil
    if not me then return nil end
    for _, c in ipairs(CHARGES) do
        if types[c.type] then
            if me:getBuffCharges(c.name:lower() .. "_charge") > 0 or (me["get" .. c.name .. "Charges"](me) or 0) > 0 then return nil end
            missing = missing or c.name
        end
    end
    return missing
end

function SkillHandler:baseCanUse(target, checks)
    checks = checks or {}
    local row = self:getSkillObject()
    if row == nil then return false, "skill not on this character" end
    if self.runner.set_ok then
        local sok, swhy = self.runner.set_ok(self)
        if not sok then return false, swhy end
    end
    if checks.enabled ~= false and self.item.enabled == false then return false, "skill is disabled" end
    if checks.cost ~= false then
        local ok, why = self:checkCost()
        if not ok then return false, why end
    end
    if checks.cooldown ~= false and not self.runner.ready(self) then return false, "on cooldown" end
    if checks.conditions ~= false then
        local ok, why = self:checkConditions(target)
        if not ok then return false, "condition failed (" .. tostring(why) .. ")" end
    end
    if checks.isTriggered ~= false then
        if self:getStat("skill_is_triggered") ~= 0 or self:getStat("skill_disabled_unless_cloned") ~= 0 then
            return false, "skill is triggered"
        end
    end
    if checks.charges ~= false then
        local charge = self:missingCharge()
        if charge then return false, "needs a " .. charge .. " Charge" end
    end
    if checks.comboCount ~= false then
        local required = self:getStat("virtual_skill_required_number_of_combo_stacks")
        if required > 0 and self:getComboCount() < required then return false, "not enough combo count" end
    end
    if checks.glory ~= false then
        local need = self:getStat("active_skill_requires_X_glory")
        if need <= 0 then need = self:getStat("virtual_amount_of_glory_required") end
        if need > 0 then
            local g = core.skill_book.get_glory(self.skillId)
            if g and (g.amount or 0) < need then return false, "not enough glory (" .. (g.amount or 0) .. "/" .. need .. ")" end
        end
    end
    return true, nil
end

function SkillHandler:canUse(target)
    return false, nil
end

function SkillHandler:overrideTarget(target, location)
    return target, location
end

function SkillHandler:use(target, location)
    target, location = self:overrideTarget(target, location)
    local opts = nil
    if self:getStat("skill_is_instant") ~= 0 then opts = { instant = true } end
    if self.runner.cast(self, target, location, opts) then self:onUse() end
end

SkillHandler.ActionFlags = { None = 0x0000, Unknown0400 = 0x0400, Unknown0040 = 0x0040, AttackWithoutMoving = 0x0001 }

function SkillHandler:getActionFlag()
    return 0x0400 + 0x0040 + 0x0001
end

function SkillHandler:castPendingNear(loc, radius)
    if not self.lastCastLoc or not loc or (self.lastExecuteTick or 0) <= 0 then return false end
    if Poe.now() - self.lastExecuteTick > self:calculateAnimationDuration() + 600 then return false end
    return self.lastCastLoc:getDistanceXY(loc) <= radius
end

function SkillHandler:startAction(target, location)
    return self.runner.cast(self, target, location, nil)
end

function SkillHandler:useSkillKey(key, target, location)
    return self.runner.cast_key(key, target, location)
end

function SkillHandler:getChannelDurationMs()
    local me = Poe.getLocalPlayer()
    local prog = me and me.e:get_action_progress()
    if not prog then return 0 end
    return (prog.channel_duration_s or prog.held_s or prog.elapsed_s or 0) * 1000
end

function SkillHandler:interact(actor)
    return self.runner.interact(self, actor)
end

function SkillHandler:useOnSelf()
    if self.runner.cast(self, "self", nil, nil) then self:onUse() end
end

function SkillHandler:useAt(location)
    if self.runner.cast(self, nil, location, nil) then self:onUse() end
end

function SkillHandler:updateActionLocation(target, location)
    self.runner.update_aim(self, target, location)
end

function SkillHandler:stopAction()
    self.runner.stop(self)
end

function SkillHandler:releaseSkill()
    self.runner.release(self)
end

function SkillHandler:stopAttacking()
    if self.thisActionInitiatedByThis and self:isCurrentAction() and self:isChannelingSkill() then
        self:stopAction()
    end
end

function SkillHandler:onUse()
    self.lastUseTick = Poe.now()
    self.nextActionInitiatedByThis = true
end

function SkillHandler:onSkillExecute()
    self.thisActionInitiatedByThis = self.nextActionInitiatedByThis
    self.nextActionInitiatedByThis = false
    self.prevExecuteTick = self.lastExecuteTick
    self.lastExecuteTick = Poe.now()
end

function SkillHandler:onPulse()
end

function SkillHandler:updateTarget(target)
    if self.thisActionInitiatedByThis and self:isCurrentAction() and self:isChannelingSkill() then
        if target then
            self:updateActionLocation(target, nil)
        else
            self:stopAction()
        end
    end
end

function SkillHandler:shouldPreventMovement(target)
    return self.thisActionInitiatedByThis and self:isCurrentAction() and self:isChannelingSkill()
end

function SkillHandler:getTargetableCorpsePlayerRange()
    return 80
end

function SkillHandler:getTargetableCorpseTargetRadius()
    return math.huge
end

function SkillHandler:isTargetableCorpse(actor)
    return true
end

function SkillHandler:getTargetableCorpse(target, location)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    location = location or (target and target:getLocation()) or me:getLocation()
    local radius = self:getTargetableCorpseTargetRadius()
    local _, canFly = self:getCurrentMaxSkillDistance()
    for _, corpse in ipairs(Poe.getUseableCorpses(self:getTargetableCorpsePlayerRange())) do
        if corpse:getLocation():getDistanceXY(location) <= radius
            and self:isTargetableCorpse(corpse)
            and me:hasLineOfSightTo(corpse:getLocation(), canFly ~= false) then
            return corpse
        end
    end
    return nil
end

function SkillHandler:needsPathfinding()
    return false
end

function SkillHandler:travel(destination, locations, costs)
    return false
end

function SkillHandler:stopTravel()
end

function SkillHandler:prefire(location)
    return false
end

function SkillHandler:drawSettings(ui)
end

SkillHandler.Poe = Poe
SkillHandler.ERarity = Poe.ERarity

return SkillHandler
