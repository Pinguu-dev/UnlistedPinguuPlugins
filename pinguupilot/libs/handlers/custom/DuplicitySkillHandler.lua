local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")

local RESTOP_MS = 500
local STARTUP_MS = 200
local IDLE_STARTUP_MS = 120
local LATE_START_MS = 1500
local STEER_MS = 75
local HEAVY_SCAN = 40
local SWING_RANGE = 32

local function near(range)
    return Poe.cached("dup_near:" .. range, function()
        local out = {}
        for _, row in ipairs(require("snapshot").threats({ range = range, limit = 60 }) or {}) do
            if row.entity then out[#out + 1] = Poe.wrap(row.entity, row) end
        end
        return out
    end)
end

local function cone_hits(a, to, foot)
    local ok, pat = pcall(a.e.get_damage_pattern, a.e)
    if not ok or not pat or pat.shape_ordinal ~= 0 or (pat.length or 0) <= 0 then return false end
    local okf, face = pcall(a.e.get_facing, a.e)
    local from = a:getWorld()
    if not okf or not face or not from then return false end
    local dx, dy = to.x - from.x, to.y - from.y
    local rotation = face.radians + (pat.rotation or 0)
    local fx, fy = math.sin(rotation), -math.cos(rotation)
    local forward = fx * dx + fy * dy
    if forward < -foot or forward > pat.length + a:getObjectSize() * Poe.CELL + foot then return false end
    local half = (pat.angle or 0) / 2
    if half <= 0 then half = 0.35 end
    return math.abs(fx * dy - fy * dx) <= math.abs(forward) * math.tan(math.min(half, 1.4)) + foot
end

local function in_cone()
    return Poe.cached("dup_cone", function()
        local me = Poe.getLocalPlayer()
        local to = me and me:getWorld()
        if not to then return false end
        local foot = me:getObjectSize() * Poe.CELL
        for _, a in ipairs(near(HEAVY_SCAN)) do
            if a:isCurrentlyLiveObject() and cone_hits(a, to, foot) then return true end
        end
        return false
    end) == true
end

local H = SkillHandler:extend()

H.shortName = "[S] Duplicity"
H.description = "Baits an incoming swing or projectile aimed at you, holds the bait, then releases so your other attacks can hit. Never baits a cone attack that is about to hit you."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "duplicity"
end)

H.settings = {
    meleeRange = 20,
    swingRange = SWING_RANGE,
    projectileRange = 30,
    maxHoldMs = 1000,
    yieldMs = 250,
    skipPrimedStun = true,
    stunBarPercent = 80,
    skipInStealth = true,
}

H.settingLabels = { meleeRange = "Walk up to (melee block)", swingRange = "Swing range", projectileRange = "Projectile block", maxHoldMs = "Hold ms", yieldMs = "Yield ms", skipPrimedStun = "Skip on stagger bar", stunBarPercent = "Stagger bar %", skipInStealth = "Skip in stealth" }

function H:setup()
    self.holdTick = 0
    self.releaseTick = 0
    self.swingId = 0
    self.pendingId = 0
    self.baited = {}
    self.stats = { cast = 0, connect = 0, whiff = 0, ended = 0, stun = 0, cone = 0, nostart = 0 }
end

function H:mark(k)
    self.stats[k] = (self.stats[k] or 0) + 1
end

function H:holdLimit()
    return math.max(100, math.min(1500, self.settings.maxHoldMs or 1000))
end

function H:yieldLimit()
    return math.max(0, math.min(1200, self.settings.yieldMs or 250))
end

function H:clearHold()
    self.holdTick = 0
    self.pendingId = 0
    self.swingId = 0
    self.staggerAtStart = nil
end

function H:isChannelingSkill()
    return true
end

function H:stunPercent()
    local me = Poe.getLocalPlayer()
    return me and me:getStunPercentage() or 0
end

function H:stunWouldWaste()
    if not self.settings.skipPrimedStun then return false end
    if self:stunPercent() >= (self.settings.stunBarPercent or 80) then return true end
    local me = Poe.getLocalPlayer()
    local st = me and me.e:get_stun()
    return st ~= nil and st.primed == true
end

function H:otherSkillPlaying()
    local me = Poe.getLocalPlayer()
    local st = me and S.actionState(me.e)
    if not st or self:isCurrentAction() then return false end
    if st.moving then return true end
    return st.busy == true and st.skill_instance_id ~= nil and st.skill_instance_id ~= self.skillId
end

function H:swinging(a)
    if not a or not a:isAlive() then return false end
    local st = S.actionState(a.e)
    return st ~= nil and st.attacking == true, st
end

function H:aimedAtMe(st)
    local me = Poe.getLocalPlayer()
    if not me then return false end
    local id = st and st.target_entity_id
    return id == nil or id == 0 or id == me:getActorId()
end

function H:token(kind, id, st)
    if kind == "p" then return "p:" .. tostring(id) end
    return "s:" .. tostring(st and st.sequence or 0)
end

local function in_high_danger()
    return Poe.cached("dup_high", function()
        local me = Poe.getLocalPlayer()
        return me ~= nil and S.highDanger(me:getLocation())
    end) == true
end

function H:swingRange()
    local range = self.settings.swingRange or 0
    return range > 0 and range or SWING_RANGE
end

function H:swingThreat(a)
    local yes, st = self:swinging(a)
    if not yes then return false end
    local d = a:getDistanceToPlayer()
    if d <= HEAVY_SCAN and in_high_danger() then return true, st end
    local range = self:swingRange()
    return d <= range and self:aimedAtMe(st) and self:isInRange(a, range, true, false), st
end

function H:projectileThreat(a)
    local range = self.settings.projectileRange or 0
    return range > 0 and a.e:is_valid() == true and self:isInRange(a, range, true, true)
end

function H:threats()
    return Poe.cached("dup_threats:" .. tostring(self.item.uid), function()
        local out = {}
        local open, any = math.huge, math.huge
        local function consider(a, tok)
            local d = a:getDistanceToPlayer()
            local t = { id = a:getActorId(), loc = a:getLocation(), tok = tok }
            if d < any then out.any, any = t, d end
            if d < open and self.baited[t.id] ~= tok then out.open, open = t, d end
        end
        for _, a in ipairs(near(math.max(HEAVY_SCAN, self:swingRange()))) do
            local yes, st = self:swingThreat(a)
            if yes then consider(a, self:token("s", nil, st)) end
        end
        local range = self.settings.projectileRange or 0
        if range > 0 then
            for _, p in ipairs(core.combat.get_projectiles({ max_distance = range + 5, hostile_only = true, at_player_only = true }) or {}) do
                local a = p.entity and p.position and Poe.wrap(p.entity, { x = p.position.x, y = p.position.y, distance = p.distance })
                if a and a.id and self:projectileThreat(a) then consider(a, self:token("p", a.id)) end
            end
        end
        return out
    end)
end

function H:findThreat(allowSpent)
    if not Poe.getLocalPlayer() then return nil end
    local found = self:threats()
    if allowSpent then return found.any end
    return found.open
end

function H:swingEnded()
    if self.swingId == 0 then return false end
    local e = core.object_manager.get_entity(self.swingId)
    if not e then return true end
    local a = Poe.wrap(e)
    if self.swingToken and self.swingToken:sub(1, 2) == "p:" then return not self:projectileThreat(a) end
    return not self:swingThreat(a)
end

function H:channelSkillId()
    local me = Poe.getLocalPlayer()
    local st = me and S.actionState(me.e)
    return st and st.skill_instance_id or self.skillId
end

function H:withLiveKey(fn, ...)
    local key = self.skillId
    self.skillId = self:channelSkillId()
    fn(self, ...)
    self.skillId = key
end

function H:sendStop()
    if self:isCurrentAction() then self:withLiveKey(self.stopAction) end
end

function H:steerChannel(loc)
    if Poe.now() - (self.steerTick or 0) <= STEER_MS then return end
    self.steerTick = Poe.now()
    local origin = Poe.getLocalPlayer():getLocation()
    if origin:getDistanceXY(loc) > 120 then loc = origin:towards(loc, 115) end
    self:withLiveKey(self.updateActionLocation, nil, loc)
end

function H:confirmSwing()
    local late = self.started
    if self.holdTick <= 0 and not self.stopSent and late and Poe.now() - late.at < LATE_START_MS then
        self.holdTick = Poe.now()
        self.pendingId, self.pendingToken = late.id, late.tok
        self.staggerAtStart, self.heldStealth = late.stagger, late.stealth
    end
    if self.pendingId == 0 or self.swingId ~= 0 then return end
    self.swingId, self.swingToken = self.pendingId, self.pendingToken
    self.baited[self.pendingId] = self.pendingToken
    self.pendingId = 0
    self.started = nil
end

function H:releaseReason()
    if self.holdTick <= 0 then return nil end
    if self:stunWouldWaste() then return "heavy stun" end
    if self.staggerAtStart and self:stunPercent() > self.staggerAtStart + 0.5 then return "stagger" end
    if not self.heldStealth and S.realStealth(self) then return "stealth" end
    if Poe.now() - self.holdTick > self:holdLimit() then return "hold done" end
    if self:swingEnded() then return "swing ended" end
    return nil
end

function H:release(reason)
    local now = Poe.now()
    if self.stopSent then
        if now - self.releaseTick > RESTOP_MS then
            self.releaseTick = now
            self:sendStop()
        end
        return
    end
    self.stopSent = true
    local map = { stagger = "connect", stealth = "connect", ["hold done"] = "whiff", ["swing ended"] = "ended", ["heavy stun"] = "stun", cone = "cone" }
    if map[reason] then self:mark(map[reason]) end
    self.releaseTick = now
    self:clearHold()
    self:sendStop()
end

function H:onPulse()
    if self.item.enabled == false then
        if self.holdTick > 0 and not self:isCurrentAction() then self:clearHold() end
        return
    end
    for id, tok in pairs(self.baited) do
        if id ~= self.swingId and id ~= self.pendingId then
            local e = core.object_manager.get_entity(id)
            local st = e and S.actionState(e)
            if not e or (tok:sub(1, 2) == "s:" and not (st and st.attacking)) then self.baited[id] = nil end
        end
    end
    if self:isCurrentAction() then
        self:confirmSwing()
        return
    end
    self.stopSent = false
    if self.holdTick > 0 and in_cone() then
        self:clearHold()
    elseif self.holdTick > 0 then
        local age = Poe.now() - self.holdTick
        if age > (self:otherSkillPlaying() and STARTUP_MS or IDLE_STARTUP_MS) then
            self:mark("nostart")
            self.releaseTick = Poe.now()
            self:clearHold()
        end
    end
end

function H:canUse(target)
    if in_cone() then return false, "cone" end
    local now = Poe.now()
    if self.holdTick > 0 and not self:isCurrentAction() and now - self.holdTick < STARTUP_MS then return true, "baiting" end
    if self:isCurrentAction() or self.holdTick > 0 then return false, "baiting" end
    if now - self.releaseTick < self:yieldLimit() then return false, "recent" end
    if self.settings.skipInStealth and S.realStealth(self) then return false, "stealth" end
    if self:otherSkillPlaying() then return false, "busy" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:stunWouldWaste() then return false, "heavy stun" end
    if not self:findThreat(false) then
        if self:findThreat(true) then return false, "already baited" end
        return false, "no swing"
    end
    return true, nil
end

function H:use(target, location)
    if self.holdTick > 0 or self:isCurrentAction() then return end
    local t = self:findThreat(false)
    if not t then return end
    if not self:startAction(nil, t.loc) then return end
    self:onUse()
    self:mark("cast")
    self.holdTick = Poe.now()
    self.stopSent = false
    self.heldStealth = S.realStealth(self)
    self.staggerAtStart = self:stunPercent()
    self.swingId = 0
    self.swingToken = nil
    self.pendingId = t.id
    self.pendingToken = t.tok
    self.started = { at = self.holdTick, id = t.id, tok = t.tok, stagger = self.staggerAtStart, stealth = self.heldStealth }
end

function H:updateTarget(target)
    if self.item.enabled == false then
        if self.holdTick > 0 and self:isCurrentAction() then self:release("disabled") end
        return
    end
    if in_cone() and self.holdTick > 0 and self:isCurrentAction() then
        self:release("cone")
        return
    end
    if self:isCurrentAction() and self.holdTick <= 0 and self.stopSent then
        local now = Poe.now()
        if now - self.releaseTick > RESTOP_MS then
            self.releaseTick = now
            self:sendStop()
        end
        return
    end
    if self.holdTick <= 0 then return end
    local reason = self:releaseReason()
    if reason then
        self:release(reason)
        return
    end
    if not self:isCurrentAction() then return end
    local id = self.swingId ~= 0 and self.swingId or self.pendingId
    local e = id ~= 0 and core.object_manager.get_entity(id) or nil
    local p = e and e:get_position()
    if p then self:steerChannel(Poe.Loc(p.x, p.y)) end
end

function H:stopAttacking()
    if self.holdTick > 0 and self:isCurrentAction() then self:release("stopped") end
end

function H:shouldPreventMovement(target)
    if in_cone() then return false end
    return self.holdTick > 0 and Poe.now() - self.holdTick <= self:holdLimit()
end

function H:getCurrentMaxSkillDistance()
    return self.settings.meleeRange or 0, false
end

function H:getActionFlag()
    return 0x0001
end

function H:debugText()
    local s = self.stats
    return ("%s | cast %d, connect %d, whiff %d, ended %d, stun %d, cone %d, nostart %d"):format(self:isCurrentAction() and "baiting" or "waiting", s.cast, s.connect, s.whiff, s.ended, s.stun, s.cone, s.nostart)
end

return H
