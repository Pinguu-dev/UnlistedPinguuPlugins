local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")

local DEFAULT_RANGE, GRACE_MS = 21, 150
local FOLLOW, OWN = "Follow Eviscerate", "Own target"

local H = SkillHandler:extend()

H.shortName = "[S] Engage"
H.description = "Melee stab that refills Frenzy Charges until Eviscerate can be used. Counts stabs that gave nothing and tries another enemy. Works best with [S] Eviscerate in the same rotation."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "engage"
end)

H.settings = {
    range = DEFAULT_RANGE,
    rangeAuto = true,
    canFly = false,
    minFrenzy = 3,
    chargeTargetMode = FOLLOW,
    detectDry = true,
    dryLimit = 3,
    unconfirmedLimit = 3,
    retryMs = 1500,
    partialFrenzy = false,
    partialMinimum = 1,
    partialWindowMs = 1500,
}

H.settingLabels = {
    rangeAuto = "Range from the weapon",
    canFly = "Reach over gaps",
    minFrenzy = "Own Frenzy target",
    chargeTargetMode = "Charge target",
    detectDry = "Detect failed gains",
    dryLimit = "Failed gains before a pause",
    unconfirmedLimit = "Unanswered stabs before a pause",
    retryMs = "Leave that enemy alone for (ms)",
    partialFrenzy = "Allow fewer charges after failed gains",
    partialMinimum = "Fewer charges: at least",
    partialWindowMs = "Fewer charges: for (ms)",
}

H.settingOptions = { chargeTargetMode = { FOLLOW, OWN } }

local function allowed(row)
    if not row then return true end
    local ok, immune = pcall(require, "bot.immune")
    if ok and type(immune) == "table" and immune.skip and immune.skip(row) then return false end
    local okb, b = pcall(require, "bot.init")
    return not (okb and type(b) == "table" and b.filter) or b.filter(row) ~= false
end

function H:frenzyCharges()
    return Poe.cached("evis:frenzy", function() return State.readFrenzy(Poe.getLocalPlayer()) end)
end

function H:eviscerateNeed()
    if self.settings.chargeTargetMode == OWN then return State.need(nil, self) end
    return State.need(State.find("[S] Eviscerate"), self)
end

function H:baseRange()
    if self.settings.rangeAuto ~= false then
        local far = self:getStat("main_hand_maximum_attack_distance")
        if far > 0 then return far end
    end
    local range = self.settings.range
    return type(range) == "number" and range > 0 and range or DEFAULT_RANGE
end

local function observe_handoff(row, charges)
    local a = row._attempt
    if not a or not a.endOwner or charges > a.before or row.item.enabled == false or row.settings.detectDry == false or row._engageArea ~= State.area() then return false end
    local evis = State.find("[S] Eviscerate")
    if not evis or not evis._chain or evis._chain.id ~= a.endOwner then return false end
    local now, paused = State.combatTime()
    if paused then return true end
    local executed = row.lastExecuteTick or 0
    if executed >= a.id and executed ~= a.executeTick then a.executeTick, a.executedAt = executed, now end
    if State.engageActive(row) then a.lastActive = now end
    if now - a.start < a.window or now - math.max(a.lastActive or a.start, a.executedAt or a.start) < GRACE_MS then return true end
    row._attempt = nil
    return true
end

local function observe(row, charges)
    if observe_handoff(row, charges) then return end
    local attempt, area = row._attempt, row._engageArea
    State.observeEngage(row, charges)
    if not attempt and not row._failedTargets then return end
    if area ~= row._engageArea or row.item.enabled == false or row.settings.detectDry == false or not Poe.getLocalPlayer() then
        row._failedTargets = nil
        return
    end
    if not attempt or row._attempt or not attempt.targetId then return end
    local id = attempt.targetId
    if charges > attempt.before then
        if row._failedTargets then row._failedTargets[id] = nil end
        return
    end
    if State.busy() then return end
    local now = State.combatTime()
    local retry = math.max(1, row.settings.retryMs or 1500)
    local limit = math.max(1, row.settings.dryLimit or 3)
    local unconfirmed = math.max(1, row.settings.unconfirmedLimit or limit)
    local failures = row._failedTargets or {}
    row._failedTargets = failures
    for other, h in pairs(failures) do
        if now >= h.expires then failures[other] = nil end
    end
    local h = failures[id] or { dry = 0, unconfirmed = 0 }
    failures[id] = h
    if attempt.executedAt or attempt.lastActive then
        h.dry += 1
    else
        h.unconfirmed += 1
    end
    if h.dry >= limit or h.unconfirmed >= unconfirmed then h.retryAt = now + retry end
    h.expires = now + retry + math.max(limit, unconfirmed) * attempt.window
end

function H:onPulse()
    self._selected = nil
    if not State.areaReady() then return end
    local charges = self:frenzyCharges()
    self._debugFrenzy = charges
    if not charges then
        State.resetEngage(self)
        self._failedTargets = nil
        return
    end
    if self.settings.rangeAuto ~= false then self.settings.range = self:baseRange() end
    observe(self, charges)
    self._debugChargeNeed = self:eviscerateNeed()
    self._debugNeed = State.need(State.find("[S] Eviscerate"), self)
end

function H:getCurrentMaxSkillDistance()
    if self.item.enabled == false or self._attempt then return 0 end
    local charges = self:frenzyCharges()
    if not charges or charges >= self:eviscerateNeed() or State.attackBlock() or State.busy() or State.engageActive(self) then return 0 end
    if not self:getSkillObject() or not self.runner.ready(self) or not self:checkCost() then return 0 end
    return self:baseRange(), self.settings.canFly == true
end

function H:meleeReach()
    return self:baseRange()
end

local function history_of(row, id, now)
    local h = row.settings.detectDry ~= false and row._failedTargets and row._failedTargets[id]
    return h and now < h.expires and h or nil
end

local function candidate(row, actor, range, now)
    local h = history_of(row, actor.id, now)
    if h and (h.retryAt or 0) > now then return nil, "target recovering" end
    local valid, issue = State.canTarget(actor)
    if not valid then return nil, issue end
    if not allowed(actor.row) then return nil, "target is skipped" end
    if not row:isInRange(actor, range, true, row.settings.canFly == true) then return nil, "target out of range" end
    return h and h.dry + h.unconfirmed or 0
end

local function pick_target(row, preferred, now)
    local range = row:baseRange()
    local score, why = nil, "no eligible target"
    if preferred then
        score, why = candidate(row, preferred, range, now)
        if score == 0 then return preferred end
    end
    local best = score and preferred or nil
    local near = best and best:getDistanceToPlayer() or math.huge
    for _, actor in ipairs(S.targets(120)) do
        local d = actor:getDistanceToPlayer()
        if d > range + 40 then break end
        if not preferred or actor.id ~= preferred.id then
            local other = candidate(row, actor, range, now)
            if other and (not score or other < score or other == score and d < near) then best, score, near = actor, other, d end
        end
    end
    return best, why
end

local function rolling()
    return Poe.cached("engage:roll", function()
        local me = Poe.getLocalPlayer()
        local a = me and S.actionState(me.e)
        if not a or a.busy == false then return false end
        local sk = a.skill
        local name = sk and (sk.active_skill_id or sk.granted_effect) or a.action
        return name ~= nil and tostring(name):lower():find("dodge", 1, true) ~= nil
    end) == true
end

function H:canUse(target)
    self._selected = nil
    if self.item.enabled == false then return false, "skill is disabled" end
    if not State.areaReady() then return false, "area loading" end
    local charges = self:frenzyCharges()
    if not charges then return false, "Frenzy unavailable" end
    local block = State.attackBlock()
    if block then return false, block end
    local evis = State.find("[S] Eviscerate")
    local owner = evis and evis:endOwner(self)
    local fallback = false
    if evis and not owner then
        evis:noteTarget(target)
        if evis:escaping() then return false, "survival move" end
        if not target then
            target = evis:stallVictim()
            fallback = target ~= nil
        end
        if State.busy() then return false, "Eviscerate running" end
    end
    if target and not State.actorId(target) then return false, "invalid target" end
    if not target and not owner then return false, "no target" end
    local now, paused = State.combatTime()
    if paused then return false, "game paused" end
    local a = self._attempt
    if a and (charges > a.before or now - a.start >= a.window) then observe(self, charges) end
    local need = self:eviscerateNeed()
    self._debugChargeNeed = need
    self._debugNeed = State.need(evis, self)
    if charges >= need then return false, "enough Frenzy Charges" end
    if self._attempt then return false, "awaiting Engage" end
    if State.engageActive(self) then return false, "Engage running" end
    if rolling() then return false, "dodge roll active" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local selected = nil
    if fallback then
        local score
        score, why = candidate(self, target, self:baseRange(), now)
        selected = score and target or nil
    else
        selected, why = pick_target(self, target, now)
    end
    if not selected then return false, why end
    self._selected = { actor = selected, owner = owner, at = Poe.now(), charges = charges }
    return true, nil
end

function H:use(target)
    local picked = self._selected
    if not picked or picked.at ~= Poe.now() then
        if not self:canUse(target) then return end
        picked = self._selected
    end
    self._selected = nil
    local evis, owner = State.find("[S] Eviscerate"), picked.owner
    if owner then
        if not evis or not evis:engageWindow(owner, self) then return end
    elseif evis and evis:tryEscape() then
        return
    end
    local actor = picked.actor
    local now = State.combatTime()
    local before = self.lastUseTick
    self:super():use(actor, nil)
    if self.lastUseTick == before then return end
    self._frenzySource = nil
    if owner then owner.interrupt = { id = self.lastUseTick, at = now - owner.start, target = actor.id } end
    if self.settings.detectDry == false then return end
    local h = history_of(self, actor.id, now)
    self._dry, self._retryAt = h and h.dry or 0, nil
    State.beginEngage(self, picked.charges, nil)
    self._attempt.targetId, self._attempt.endOwner = actor.id, owner and owner.id
end

function H:debugText()
    return ("Frenzy %s/%s%s, failed gains %d"):format(tostring(self._debugFrenzy or "?"), tostring(self._debugChargeNeed or "?"), self._attempt and ", waiting for the gain" or "", self._dry or 0)
end

return H
