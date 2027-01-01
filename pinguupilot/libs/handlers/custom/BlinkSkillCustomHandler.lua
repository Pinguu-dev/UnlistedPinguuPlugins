local Base = require("handlers.BlinkSkillHandler")
local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local Travel = require("travel")
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")

local WELLS_AO = "Metadata/Effects/Spells/monsters_effects/League_Abyss/general_effects/wells_of_darkness/ground_darkness.ao"
local SOULCANO_AO = "Metadata/Monsters/MonsterMods/LeagueAbyss/Soulcano/volcano.ao"
local ENEMY_WEIGHT = 10
local DISTANCE_REWARD = 2
local WELLS_RANGE = 200
local WELLS_RARE_RANGE = 100
local RAYCAST_DISTANCE_LIMIT = 100

local H = Base:extend()

H.shortName = "[S] Blink"
H.description = "Travel blink along the path, plus optional defensive blinks (danger, crowding), Soulcano escape and teleport into Wells of Darkness."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "blink"
end)

H.settings = {
    range = 50,
    rangeAuto = true,
    canFly = true,
    useLenientLos = false,
    collisionRadius = 1,
    collisionRadiusAuto = true,
    useTravel = true,
    minGain = 20,
    notNearEnemies = false,
    notNearEnemiesRange = 0,
    teleportToWells = false,
    avoidSoulcano = true,
    defensiveEnabled = false,
    defensiveTriggerRange = 30,
    defensiveMinGain = 10,
    positionEnemyCheckRadius = 35,
    useOffensive = false,
    optimizeOffensivePlacement = true,
}

H.settingLabels = { useLenientLos = "Lenient line of sight", collisionRadiusAuto = "Collision radius automatic", defensiveEnabled = "Defensive mode", defensiveTriggerRange = "Defensive trigger", defensiveMinGain = "Defensive min gain", positionEnemyCheckRadius = "Count enemies at landing within" }

local function opening_portal()
    local a = State.animation(Poe.getLocalPlayer())
    return a ~= nil and type(a.name) == "string" and a.name:find("^portal_") ~= nil
end

local function enemies_close(me, range, los)
    local loc = me:getLocation()
    return (core.combat.count_enemies({ x = loc.X, y = loc.Y }, range, { los = los, flyable = los }) or 0) > 0
end

function H:onPulse()
    Base.onPulse(self)
    if self.settings.collisionRadiusAuto then self.settings.collisionRadius = 1 end
end

function H:raycast(from, to)
    if self.settings.useLenientLos then return Poe.raycast(from, to, self.settings.canFly) end
    local ray = core.nav.raycast({ x = from.X, y = from.Y }, { x = to.X, y = to.Y }, { layer = self.settings.canFly and "projectile" or "walk", object_size = self.settings.collisionRadius })
    if ray and ray.blocked and ray.hit then return true, Poe.Loc(ray.hit.x, ray.hit.y) end
    return false, nil
end

function H:checkDirection(origin, direction, locations, costs)
    local _, hit = self:raycast(origin, direction)
    local placement = hit or direction
    local cost = math.huge
    for i = 1, #locations do
        local finish = locations[i]
        local dist, optimal = Travel.pointSegment(placement, locations[i - 1] or origin, finish)
        if dist <= RAYCAST_DISTANCE_LIMIT or i == 1 then
            local c = costs[i] + dist + optimal:getDistanceXY(finish)
            if c < cost and Poe.hasLineOfSight(optimal, placement, false) then cost = c end
        end
    end
    return placement, cost
end

function H:blinkTo(location)
    Base.blinkTo(self, S.clamp(Poe.getLocalPlayer():getLocation(), location, self.settings.range))
end

function H:travel(destination, locations, costs)
    if opening_portal() then return false end
    return Base.travel(self, destination, locations, costs)
end

function H:canBlink()
    return self:baseCanUse(nil) and self:hasReservation()
end

function H:getActionFlag()
    return 0x0404
end

function H:countAround(loc, radius)
    local n = 0
    for _, a in ipairs(S.targets(150)) do
        if a:getLocation():getDistanceXY(loc) <= radius then n += 1 end
    end
    return n
end

function H:rareNearby()
    for _, a in ipairs(S.targets(WELLS_RARE_RANGE)) do
        if a:getRarity() >= ERarity.Rare and a:getDistanceToPlayer() <= WELLS_RARE_RANGE then return true end
    end
    return false
end

function H:closestWell()
    if not self:rareNearby() then return nil end
    local me = Poe.getLocalPlayer()
    local pLoc = me:getLocation()
    local best, bd = nil, math.huge
    for _, w in ipairs(Poe.getActorsByAnimatedMetaPath(WELLS_AO)) do
        local d = pLoc:getDistanceXY(w:getLocation())
        if d < bd and d <= WELLS_RANGE then best, bd = w:getLocation(), d end
    end
    return best
end

function H:soulcanoLoc()
    local me = Poe.getLocalPlayer()
    local pLoc = me:getLocation()
    local best, bd = nil, math.huge
    for _, s in ipairs(Poe.getActorsByAnimatedMetaPath(SOULCANO_AO)) do
        local d = pLoc:getDistanceXY(s:getLocation())
        if d < bd then best, bd = s:getLocation(), d end
    end
    return best, bd
end

function H:soulcanoEscape(pLoc, from)
    local best, bestD = nil, 0
    for _ = 1, 8 do
        local a = math.random() * math.pi * 2
        local r = self.settings.range * (0.5 + math.random() * 0.5)
        local c = core.nav.find_walkable_cell(pLoc.X + math.cos(a) * r, pLoc.Y + math.sin(a) * r, 6)
        if c then
            local spot = Poe.Loc(c.x, c.y)
            local d = spot:getDistanceXY(from)
            if d > bestD then best, bestD = spot, d end
        end
    end
    return best
end

function H:defensiveSpot()
    local me = Poe.getLocalPlayer()
    local pLoc = me:getLocation()
    local range = self.settings.range
    if S.highDanger(pLoc) then
        local safe = core.nav.find_safe_cell({ x = pLoc.X, y = pLoc.Y }, { max_distance = range })
        if safe and safe.safe then
            local spot = Poe.Loc(safe.x, safe.y)
            local d = pLoc:getDistanceXY(spot)
            if d <= range and d >= 5 then
                return spot, d * DISTANCE_REWARD - self:countAround(spot, self.settings.positionEnemyCheckRadius) * ENEMY_WEIGHT, true
            end
        end
        return nil, 0, true
    end
    if self:countAround(pLoc, range) == 0 then return nil, 0, false end
    local best, bestScore = nil, -math.huge
    for _, dist in ipairs({ range * 0.5, range * 0.75, range }) do
        for angle = 0, 315, 45 do
            local r = math.rad(angle)
            local c = core.nav.find_walkable_cell(pLoc.X + math.cos(r) * dist, pLoc.Y + math.sin(r) * dist, 6, { reachable = not self.settings.canFly })
            if c then
                local spot = Poe.Loc(c.x, c.y)
                local d = pLoc:getDistanceXY(spot)
                if d <= range and d >= 5 and not S.highDanger(spot) and Poe.hasLineOfSight(pLoc, spot, self.settings.canFly) then
                    local danger = S.danger(spot)
                    local score = d * DISTANCE_REWARD - self:countAround(spot, self.settings.positionEnemyCheckRadius) * ENEMY_WEIGHT - ((danger and danger.in_danger) and 50 or 0)
                    if score > bestScore then best, bestScore = spot, score end
                end
            end
        end
    end
    return best, bestScore, false
end

function H:findBlinkSpot()
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    if self.settings.teleportToWells then
        local w = self:closestWell()
        if w and self:canBlink() then return w, "wells" end
    end
    if self.settings.avoidSoulcano then
        local from, d = self:soulcanoLoc()
        if from and d <= 1 then
            local spot = self:soulcanoEscape(me:getLocation(), from)
            if spot and self:canBlink() then return spot, "soulcano" end
        end
    end
    if not self.settings.defensiveEnabled then return nil end
    if self.settings.teleportToWells and self:closestWell() then return nil end
    local pLoc = me:getLocation()
    local danger = S.highDanger(pLoc)
    if not danger then
        if not enemies_close(me, self.settings.range, false) then return nil end
        if not enemies_close(me, self.settings.defensiveTriggerRange, true) then return nil end
    end
    local spot, gain = self:defensiveSpot()
    if not spot then return nil end
    if not danger and gain < self.settings.defensiveMinGain then return nil end
    if not self:canBlink() then return nil end
    return spot, danger and "danger" or "normal"
end

function H:canUse(target)
    self.blinkSpot, self.blinkKind = nil, nil
    if opening_portal() then return false, "opening portal" end
    local spot, kind = self:findBlinkSpot()
    if spot then
        self.blinkSpot, self.blinkKind = spot, kind
        return true, nil
    end
    if self.settings.useOffensive then return Base.canUse(self, target) end
    return false, "no blink spot"
end

function H:use(target, location)
    local spot, kind = self.blinkSpot, self.blinkKind
    self.blinkSpot, self.blinkKind = nil, nil
    if opening_portal() then return end
    if spot then
        self.lastKind = kind
        self:super():use(nil, spot)
        return
    end
    if self.settings.useOffensive then Base.use(self, target, location) end
end

function H:debugText()
    return "last defensive blink: " .. tostring(self.lastKind or "-")
end

return H
