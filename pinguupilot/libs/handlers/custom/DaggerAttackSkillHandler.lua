local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")

local MIN_STEP = 8
local EXTRACT_NEAR = 25
local GANK_COUNT = 3
local GANK_RANGE = 20
local SWARM_COUNT = 4
local SWARM_RANGE = 25
local ENGULFED = "engulfed_in_darkness"

local HANDLED = {
    whirling_blades = true,
    blade_of_night = true,
    shadow_assault = true,
    ethereal_knives = true,
    viper_strike = true,
    shadow_extraction = true,
    nightmare = true,
}

local SKILL_DEFAULTS = {
    shadow_assault = { range = 25, stealthRange = 70, minRarity = ERarity.Rare, stealthMinRarity = ERarity.Magic },
    shadow_extraction = { range = 25, stealthRange = 25, needEngulfed = true },
    blade_of_night = { range = 20, stealthRange = 90 },
    nightmare = { range = 100, minShades = 1 },
}

local H = SkillHandler:extend()

H.shortName = "[S] Dagger"
H.description = "Shadow dagger skills: Assault, Extraction, Blade of Night, Whirling Blades, Ethereal Knives, Viper Strike, Nightmare. Separate range / min rarity / impale rules in and out of stealth (Eclipse counts as stealth)."
H.manualOnly = true

H:setCanHandle(function(info)
    return HANDLED[info.id] == true or info.name == "Nightmare"
end)

H.settings = {
    range = 40,
    stealthRange = 40,
    minRarity = ERarity.White,
    stealthMinRarity = ERarity.White,
    impaleStacks = 0,
    stealthImpaleStacks = 0,
    impaleCap = 0,
    stealthImpaleCap = 0,
    canFly = false,
    stealthCanFly = false,
    needEngulfed = false,
    minShades = 1,
    stealthFillBelow = -1,
    orbit = 22,
    castRange = 15,
    spinMs = 150,
}

H.settingLabels = {
    stealthRange = "Range in stealth", minRarity = "Min rarity", stealthMinRarity = "Min rarity in stealth",
    impaleStacks = "Need impale stacks", stealthImpaleStacks = "Need impale stacks in stealth",
    impaleCap = "Impale until (0 = off)", stealthImpaleCap = "Impale until in stealth", stealthCanFly = "Can fly in stealth",
    needEngulfed = "Need Engulfed (Extraction)", minShades = "Min shades (Nightmare)", stealthFillBelow = "Fill shades below in stealth (Assault, -1 = shade limit, 0 = off)", orbit = "Orbit radius (Whirl)",
    castRange = "Spin step (Whirl)", spinMs = "Spin lock ms (Whirl)",
}

function H:sid()
    if self.item.id == "nightmare" or self.item.name == "Nightmare" then return "nightmare" end
    return self.item.id
end

function H:setup()
    local spec = SKILL_DEFAULTS[self:sid() or ""]
    local s = self.settings
    if spec and not s.defaultsApplied and s.range == 40 and s.stealthRange == 40 and s.minRarity == 0 and s.stealthMinRarity == 0 and s.needEngulfed == false then
        for k, v in pairs(spec) do s[k] = v end
    end
    s.defaultsApplied = true
end

function H:isWhirl() return self:sid() == "whirling_blades" end
function H:isNightmare() return self:sid() == "nightmare" end
function H:isKnives() return self:sid() == "ethereal_knives" end
function H:usesCap() return self:isWhirl() or self:isKnives() end

function H:currentRange()
    if self:isNightmare() or self:sid() == "viper_strike" or not S.inStealth(self) then return self.settings.range or 0 end
    return self.settings.stealthRange or self.settings.range or 0
end

function H:currentFly()
    if self:isWhirl() then return true end
    if S.inStealth(self) and self:sid() ~= "viper_strike" then return self.settings.stealthCanFly == true end
    return self.settings.canFly == true
end

function H:combat()
    return Poe.cached("dagger_combat", function()
        local out = {}
        for _, a in ipairs(S.targets(150)) do
            if a:isAlive() then out[#out + 1] = { a = a, d = a:getDistanceToPlayer(), r = a:getRarity(), prey = a:hasBuff("bloodstalker_designated") } end
        end
        return out
    end)
end

function H:focus(target, range, fly)
    return Poe.cached("dagger_focus:" .. range .. (fly and "f" or "w"), function()
        local rare, rd, prey, pd, close, cd, swarm, sd, n = nil, math.huge, nil, math.huge, nil, math.huge, nil, math.huge, 0
        for _, c in ipairs(self:combat()) do
            if c.d <= SWARM_RANGE then n += 1 end
            if c.d <= range and self:isInRange(c.a, range, true, fly) then
                if c.d < cd then close, cd = c.a, c.d end
                if c.d <= SWARM_RANGE and c.d < sd then swarm, sd = c.a, c.d end
                if c.prey and c.d < pd then prey, pd = c.a, c.d end
                if c.r >= ERarity.Rare and c.d < rd then rare, rd = c.a, c.d end
            end
        end
        local picked = rare or prey or close
        if n >= SWARM_COUNT and swarm then picked = swarm end
        return picked or false
    end) or target
end

function H:enemyInRange()
    local range = self.settings.range or 100
    if range <= 0 then return true end
    for _, c in ipairs(self:combat()) do
        if c.d <= range and self:isInRange(c.a, range, true, true) then return true end
    end
    return false
end

function H:stealthFillAny()
    if self:sid() ~= "shadow_assault" or not S.inStealth(self) then return false end
    local below = self.settings.stealthFillBelow
    if below == nil or below < 0 then below = S.shadeLimit(self) end
    return below > 0 and S.shades(self) < below
end

function H:assaultReady(target)
    for _, row in ipairs(State.rows()) do
        if row ~= self and row.item.enabled ~= false and row.item.id == "shadow_assault" and row:canUse(target) then return true end
    end
    return false
end

function H:canUseNightmare()
    if S.shades(self) < math.max(0, self.settings.minShades or 0) then return false, "shades" end
    if not self:enemyInRange() then return false, "no enemy in range" end
    return self:baseCanUse(nil)
end

function H:castReach()
    return math.max(MIN_STEP, self.settings.castRange or 15)
end

function H:clampCast(spot)
    local me = Poe.getLocalPlayer()
    if not me or not spot then return spot end
    return S.clamp(me:getLocation(), spot, self:castReach())
end

function H:markSpin()
    self.spinUntil = Poe.now() + math.max(0, self.settings.spinMs or 150)
end

function H:ganked()
    if not self:isWhirl() then return false end
    local me = Poe.getLocalPlayer()
    return me ~= nil and me:getCloseAttackableEnemyCount(GANK_RANGE) >= GANK_COUNT
end

function H:awayFromPack()
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local origin = me:getLocation()
    local c = self:combat()[1]
    if not c then return nil end
    local from = c.a:getLocation()
    local d = origin:getDistanceXY(from)
    if d < 1 then return nil end
    return self:clampCast(from:towards(origin, d + self:castReach()))
end

function H:needsPathfinding()
    return self:isWhirl()
end

function H:pathSpot(destination, locations)
    local me = Poe.getLocalPlayer()
    if not me or not destination then return nil end
    local origin = me:getLocation()
    local reach = self:castReach()
    local aim, aimLeft = destination, origin:getDistanceXY(destination)
    for _, loc in ipairs(locations or {}) do
        local d, left = origin:getDistanceXY(loc), loc:getDistanceXY(destination)
        if d >= MIN_STEP and d <= reach and left < aimLeft then aim, aimLeft = loc, left end
    end
    local step = math.min(reach, origin:getDistanceXY(aim))
    if step < MIN_STEP then return nil end
    local spot = origin:towards(aim, step)
    if spot:getDistanceXY(destination) + MIN_STEP >= origin:getDistanceXY(destination) then return nil end
    return self:clampCast(spot)
end

function H:targetNeedingImpale()
    local stealth = S.inStealth(self)
    local range, fly = self:currentRange(), self:currentFly()
    local minR = stealth and self.settings.stealthMinRarity or self.settings.minRarity
    local cap = stealth and self.settings.stealthImpaleCap or self.settings.impaleCap
    local first, sawRange, sawRarity = nil, false, false
    self.orbitBoss = nil
    for _, c in ipairs(self:combat()) do
        if c.d <= range + 10 and self:isInRange(c.a, range, true, fly) then
            sawRange = true
            if (minR or 0) <= 0 or c.r >= minR then
                sawRarity = true
                if (cap or 0) <= 0 or S.impaleStacks(c.a) < cap then
                    first = first or c.a
                    if c.r >= ERarity.Unique then
                        self.orbitBoss = c.a
                        self.impaleReason = nil
                        return c.a
                    end
                end
            end
        end
    end
    if first then
        self.impaleReason = nil
        return first
    end
    self.impaleReason = (sawRange and not sawRarity) and "target rarity too low" or (sawRarity and "impale full" or "no target")
    return nil
end

function H:circleSpot(boss)
    local me = Poe.getLocalPlayer()
    if not me or not boss then return nil end
    local origin, center = me:getLocation(), boss:getLocation()
    local radius = math.max(MIN_STEP, self.settings.orbit or 22)
    local step = self:castReach()
    local dx, dy = origin.X - center.X, origin.Y - center.Y
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 1 then dx, dy, d = 1, 0, 1 end
    if math.abs(d - radius) > step then
        local want = d > radius and math.max(radius, d - step) or math.min(radius, d + step)
        return self:clampCast(Poe.Loc(center.X + dx / d * want, center.Y + dy / d * want))
    end
    local angle = math.atan2(dy, dx) + step / radius
    return self:clampCast(Poe.Loc(center.X + math.cos(angle) * radius, center.Y + math.sin(angle) * radius))
end

function H:aimSpot()
    local me = Poe.getLocalPlayer()
    local st = me and S.actionState(me.e)
    if not st or not st.moving or not st.target_pos then return nil end
    local dest = Poe.Loc(st.target_pos.x, st.target_pos.y)
    return self:pathSpot(dest, { dest })
end

function H:travel(destination, locations, costs)
    if not self:isWhirl() or S.playerBuff("eclipse") or S.oneEnemy() then return false end
    local now = Poe.now()
    if (self.spinUntil or 0) > now then return true end
    if not self:ganked() and not self:targetNeedingImpale() then return false end
    if not self:baseCanUse(nil) then return false end
    local spot = (self:ganked() and self:awayFromPack()) or (self.orbitBoss and self:circleSpot(self.orbitBoss)) or self:pathSpot(destination, locations)
    if not spot then return false end
    self:markSpin()
    self:super():use(nil, spot)
    return true
end

function H:keepsAction()
    local id = self:sid()
    if id == "shadow_assault" or id == "shadow_extraction" then return true end
    return id == "blade_of_night" and S.inStealth(self)
end

function H:closestMatching(range, fly, fn)
    local best, bd = nil, math.huge
    for _, c in ipairs(self:combat()) do
        if c.d < bd and fn(c) and self:isInRange(c.a, range, true, fly) then best, bd = c.a, c.d end
    end
    return best
end

function H:attackTarget(target)
    local range, fly = self:currentRange(), self:currentFly()
    if self:sid() == "shadow_assault" and S.playerBuff("eclipse") then
        local boss = self:closestMatching(range, fly, function(c) return c.r >= ERarity.Unique end)
        if boss then return boss end
    end
    local focus = self:focus(target, range, fly)
    if self:sid() ~= "shadow_extraction" then return focus end
    if not self.settings.needEngulfed then return focus end
    if focus and focus:hasBuff(ENGULFED) and self:isInRange(focus, range, true, fly) then return focus end
    return self:closestMatching(range, fly, function(c) return c.a:hasBuff(ENGULFED) end)
end

function H:extractionSpot(actor)
    local me = Poe.getLocalPlayer()
    if not me or not actor then return nil end
    local origin, center = me:getLocation(), actor:getLocation()
    local radius = math.max(MIN_STEP, self.settings.orbit or 22)
    local dx, dy = origin.X - center.X, origin.Y - center.Y
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 1 then dx, dy, d = 1, 0, 1 end
    local spot
    if math.abs(d - radius) > EXTRACT_NEAR then
        local want = d > radius and math.max(radius, d - EXTRACT_NEAR) or math.min(radius, d + EXTRACT_NEAR)
        spot = Poe.Loc(center.X + dx / d * want, center.Y + dy / d * want)
    else
        local angle = math.atan2(dy, dx) + EXTRACT_NEAR / radius
        spot = Poe.Loc(center.X + math.cos(angle) * radius, center.Y + math.sin(angle) * radius)
    end
    return S.clamp(origin, spot, EXTRACT_NEAR)
end

function H:getActionFlag()
    if self:isWhirl() or self:keepsAction() then return 0x0400 end
    return 0x0401
end

function H:updateTarget(target)
    if self:sid() == "shadow_extraction" and self.thisActionInitiatedByThis and self:isCurrentAction() and self:isChannelingSkill()
        and Poe.now() - self.lastExecuteTick >= self:calculateAnimationDuration() then
        local t = self:attackTarget(target)
        local spot = t and t:isAlive() and self:extractionSpot(t)
        if spot then
            self:updateActionLocation(nil, spot)
            return
        end
    end
    self:super():updateTarget(target)
end

function H:shouldPreventMovement(target)
    if (self.spinUntil or 0) > Poe.now() then return true end
    return SkillHandler.shouldPreventMovement(self, target)
end

function H:canUseWhirl()
    if S.playerBuff("eclipse") then return false, "eclipse" end
    local ok, why = self:baseCanUse(nil)
    if not ok then return false, why end
    if (self.spinUntil or 0) > Poe.now() then return false, "spin" end
    if S.oneEnemy() then return false, "single" end
    if self:ganked() and self:awayFromPack() then return true, nil end
    if not self:targetNeedingImpale() then return false, self.impaleReason or "impale full" end
    if self.orbitBoss and self:circleSpot(self.orbitBoss) then return true, nil end
    if not self:aimSpot() then return false, "no path" end
    return true, nil
end

function H:canUse(target)
    if self:isNightmare() then return self:canUseNightmare() end
    if self:isWhirl() then return self:canUseWhirl() end
    local stealth = S.inStealth(self)
    local range, fly = self:currentRange(), self:currentFly()
    local t = self:attackTarget(target)
    if not t or not t:isAlive() then
        if self:sid() == "shadow_extraction" and self.settings.needEngulfed and self:focus(nil, range, fly) then return false, "not engulfed" end
        return false, "no target"
    end
    if self:usesCap() then
        if not self:isInRange(t, range, true, fly) then return false, "target out of range" end
        local minR = stealth and self.settings.stealthMinRarity or self.settings.minRarity
        if (minR or 0) > 0 and t:getRarity() < minR then return false, "target rarity too low" end
        local cap = stealth and self.settings.stealthImpaleCap or self.settings.impaleCap
        if (cap or 0) > 0 and S.impaleStacks(t) >= cap then return false, "impale full" end
    end
    local ok, why = self:baseCanUse(t)
    if not ok then return false, why end
    if self:usesCap() then
        if self:isKnives() and S.oneEnemy() and S.playerBuff("eclipse") then return false, "single" end
        if self:isKnives() and self:assaultReady(target) then return false, "Shadow Assault first" end
        return true, nil
    end
    if not self:isInRange(t, range, true, fly) then return false, "target out of range" end
    local need = stealth and self.settings.stealthImpaleStacks or self.settings.impaleStacks
    local minR = stealth and self.settings.stealthMinRarity or self.settings.minRarity
    local id = self:sid()
    if id == "blade_of_night" and S.oneEnemy() and S.playerBuff("eclipse") and t:hasBuff(ENGULFED) then return false, "darkness" end
    if id == "shadow_assault" then
        local single = S.oneEnemy()
        if not stealth and not single then return false, "stealth" end
        if single and not S.playerBuff("eclipse") or self:stealthFillAny() then minR = 0 end
    end
    if (minR or 0) > 0 and t:getRarity() < minR then return false, "target rarity too low" end
    if (need or 0) > 0 and S.impaleStacks(t) < need then return false, "impale stacks" end
    return true, nil
end

function H:use(target, location)
    if self:isNightmare() then
        self:useOnSelf()
        return
    end
    if self:isWhirl() then
        if S.playerBuff("eclipse") or S.oneEnemy() then return end
        local gank = self:ganked()
        if not gank and not self:targetNeedingImpale() then return end
        local spot = (gank and self:awayFromPack()) or (self.orbitBoss and self:circleSpot(self.orbitBoss)) or self:aimSpot()
        if not spot then return end
        self:markSpin()
        self:super():use(nil, spot)
        return
    end
    local t = self:attackTarget(target)
    if not t or not t:isAlive() then return end
    if self:sid() == "shadow_extraction" then
        local spot = self:extractionSpot(t)
        if not spot then return end
        if self:isCurrentAction() then
            self:updateActionLocation(nil, spot)
            return
        end
        self:super():use(nil, spot)
        return
    end
    self:super():use(t, location or t:getLocation())
end

function H:getCurrentMaxSkillDistance()
    if self:isNightmare() then return 0, false end
    return self:currentRange(), self:currentFly()
end

function H:debugText()
    return ("%s | stealth %s | shades %d/%d | glory %d"):format(tostring(self:sid()), S.inStealth(self) and "yes" or "no", S.shades(self), S.shadeLimit(self), self:getGlory())
end

return H
