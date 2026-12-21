local Base = require("handlers.BlinkSkillHandler")
local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")

local WELLS_AO = "Metadata/Effects/Spells/monsters_effects/League_Abyss/general_effects/wells_of_darkness/ground_darkness.ao"
local SOULCANO_AO = "Metadata/Monsters/MonsterMods/LeagueAbyss/Soulcano/volcano.ao"
local ENEMY_WEIGHT = 10
local DISTANCE_REWARD = 2
local WELLS_RANGE = 200
local WELLS_RARE_RANGE = 100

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

H.settingLabels = { defensiveEnabled = "Defensive mode", defensiveTriggerRange = "Defensive trigger", defensiveMinGain = "Defensive min gain", positionEnemyCheckRadius = "Count enemies at landing within" }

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
        if w and self:baseCanUse(nil) then return w, "wells" end
    end
    if self.settings.avoidSoulcano then
        local from, d = self:soulcanoLoc()
        if from and d <= 1 then
            local spot = self:soulcanoEscape(me:getLocation(), from)
            if spot and self:baseCanUse(nil) then return spot, "soulcano" end
        end
    end
    if not self.settings.defensiveEnabled then return nil end
    if self.settings.teleportToWells and self:closestWell() then return nil end
    local pLoc = me:getLocation()
    local danger = S.highDanger(pLoc)
    if not danger then
        if me:getCloseAttackableEnemyCount(self.settings.range) == 0 then return nil end
        if me:getCloseAttackableEnemyCount(self.settings.defensiveTriggerRange) == 0 then return nil end
    end
    local spot, gain = self:defensiveSpot()
    if not spot then return nil end
    if not danger and gain < self.settings.defensiveMinGain then return nil end
    if not self:baseCanUse(nil) then return nil end
    return spot, danger and "danger" or "normal"
end

function H:canUse(target)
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
