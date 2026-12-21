local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")

local RESTOP_MS = 500
local STARTUP_MS = 200
local IDLE_STARTUP_MS = 120
local HEAVY_SCAN = 40

local H = SkillHandler:extend()

H.shortName = "[S] Duplicity"
H.description = "Baits an incoming swing or projectile aimed at you, holds the bait, then releases so your other attacks can hit. Never baits cone attacks."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "duplicity"
end)

H.settings = {
    swingRange = 32,
    projectileRange = 30,
    maxHoldMs = 1000,
    yieldMs = 250,
    skipPrimedStun = true,
    stunBarPercent = 80,
    skipInStealth = true,
}

H.settingLabels = { swingRange = "Swing range", projectileRange = "Projectile block", maxHoldMs = "Hold ms", yieldMs = "Yield ms", skipPrimedStun = "Skip on stagger bar", stunBarPercent = "Stagger bar %" }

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
    if not st or not st.busy or st.moving then return false end
    return st.skill_instance_id ~= nil and st.skill_instance_id ~= self.skillId and not self:isCurrentAction()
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

function H:findThreat(allowSpent)
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local high = S.highDanger(me:getLocation())
    local open, od, any, ad = nil, math.huge, nil, math.huge
    local function consider(t)
        if t.d < ad then any, ad = t, t.d end
        if self.baited[t.id] ~= t.tok and t.d < od then open, od = t, t.d end
    end
    local reach = math.max(HEAVY_SCAN, self.settings.swingRange or 32)
    for _, a in ipairs(S.targets(reach + 10)) do
        local d = a:getDistanceToPlayer()
        if d <= reach then
            local yes, st = self:swinging(a)
            if yes then
                local ok = (high and d <= HEAVY_SCAN) or (self:aimedAtMe(st) and d <= (self.settings.swingRange or 32) and self:isInRange(a, self.settings.swingRange, true, false))
                if ok then consider({ id = a:getActorId(), d = d, loc = a:getLocation(), tok = self:token("s", nil, st), kind = "s" }) end
            end
        end
    end
    if (self.settings.projectileRange or 0) > 0 then
        for _, p in ipairs(core.combat.get_projectiles({ max_distance = self.settings.projectileRange + 5, hostile_only = true, at_player_only = true }) or {}) do
            if p.id and p.position then
                consider({ id = p.id, d = p.distance or 0, loc = Poe.Loc(p.position.x, p.position.y), tok = self:token("p", p.id), kind = "p" })
            end
        end
    end
    if allowSpent then return any end
    return open
end

function H:swingEnded()
    local id = self.swingId ~= 0 and self.swingId or self.pendingId
    if id == 0 then return false end
    local e = core.object_manager.get_entity(id)
    if not e then return true end
    if self.swingToken and self.swingToken:sub(1, 2) == "p:" then return false end
    local st = S.actionState(e)
    return not (st and st.attacking == true)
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
            self:stopAction()
        end
        return
    end
    self.stopSent = true
    local map = { stagger = "connect", stealth = "connect", ["hold done"] = "whiff", ["swing ended"] = "ended", ["heavy stun"] = "stun", cone = "cone" }
    if map[reason] then self:mark(map[reason]) end
    self.releaseTick = now
    self:clearHold()
    self:stopAction()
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
        if self.pendingId ~= 0 and self.swingId == 0 then
            self.swingId = self.pendingId
            self.swingToken = self.pendingToken
            if self.pendingToken then self.baited[self.pendingId] = self.pendingToken end
            self.pendingId = 0
        end
        return
    end
    self.stopSent = false
    if self.holdTick > 0 then
        local age = Poe.now() - self.holdTick
        if age > (self:otherSkillPlaying() and STARTUP_MS or IDLE_STARTUP_MS) then
            self:mark("nostart")
            self.releaseTick = Poe.now()
            self:clearHold()
        end
    end
end

function H:canUse(target)
    if S.coneAt() then return false, "cone" end
    local now = Poe.now()
    if self.holdTick > 0 and not self:isCurrentAction() and now - self.holdTick < STARTUP_MS then return false, "baiting" end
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
    self.holdTick = Poe.now()
    self.stopSent = false
    self.heldStealth = S.realStealth(self)
    self.staggerAtStart = self:stunPercent()
    self.swingId = 0
    self.swingToken = nil
    self.pendingId = t.id
    self.pendingToken = t.tok
    self:mark("cast")
    if self:startAction(nil, t.loc) then self:onUse() end
end

function H:updateTarget(target)
    if self.item.enabled == false then
        if self.holdTick > 0 and self:isCurrentAction() then self:release("disabled") end
        return
    end
    if S.coneAt() and self.holdTick > 0 and self:isCurrentAction() then
        self:release("cone")
        return
    end
    if self:isCurrentAction() and self.holdTick <= 0 and self.stopSent then
        local now = Poe.now()
        if now - self.releaseTick > RESTOP_MS then
            self.releaseTick = now
            self:stopAction()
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
    if p and Poe.now() - (self.steerTick or 0) > 75 then
        self.steerTick = Poe.now()
        self:updateActionLocation(nil, Poe.Loc(p.x, p.y))
    end
end

function H:stopAttacking()
    if self.holdTick > 0 and self:isCurrentAction() then self:release("stopped") end
end

function H:shouldPreventMovement(target)
    if S.coneAt() then return false end
    return self.holdTick > 0 and Poe.now() - self.holdTick <= self:holdLimit()
end

function H:getCurrentMaxSkillDistance()
    return 0, false
end

function H:getActionFlag()
    return 0x0001
end

function H:debugText()
    local s = self.stats
    return ("%s | cast %d, connect %d, whiff %d, ended %d, stun %d, cone %d, nostart %d"):format(self:isCurrentAction() and "baiting" or "waiting", s.cast, s.connect, s.whiff, s.ended, s.stun, s.cone, s.nostart)
end

return H
