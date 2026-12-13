local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local FOG_PROJECTILE_RANGE = 150
local RARITY_KEYS = { [0] = "White", [1] = "Magic", [2] = "Rare", [3] = "Unique" }

local IceShot2SkillHandler = SkillHandler:extend()

IceShot2SkillHandler.shortName = "Ice Shot 2"
IceShot2SkillHandler.description = "Ice Shot that never aims at unhittable targets (walls, objects, big height difference) and optionally aims at the densest cone of enemies (weighted by distance zone and rarity). Void Fog: never shoots the immune monster or into its fog, kills it the moment it leaves."

IceShot2SkillHandler:setCanHandle(function(info)
    return false
end)

IceShot2SkillHandler.settings = {
    range = 60,
    canFly = false,
    maxZDiff = 50,
    blockCheck = true,
    conePriority = true,
    coneAngle = 60,
    coneRange = 60,
    radialDensity = false,
    closeWeight = 3,
    mediumWeight = 2,
    farWeight = 1,
    rarityWeighting = false,
    weightWhite = 1,
    weightMagic = 2,
    weightRare = 4,
    weightUnique = 6,
    handleVoidFog = false,
    fogAvoidAngle = 90,
    fogSafeRadius = 20,
    fogScanRadius = 150,
    fogTrackGraceMs = 2000,
}

function IceShot2SkillHandler:setup()
    self.fogTracked = {}
    self.lockedFogId = nil
end

local function normalizeAngle(a)
    while a > math.pi do a = a - 2 * math.pi end
    while a < -math.pi do a = a + 2 * math.pi end
    return a
end

local function angleTo(from, to)
    return math.atan2(to.Y - from.Y, to.X - from.X)
end

local function gridPoint(origin, angle, dist)
    return Poe.Loc(origin.X + math.cos(angle) * dist, origin.Y + math.sin(angle) * dist)
end

local function scanVoidFog(actor)
    local base = actor:hasBuff("abyss_lightless_well")
    local immune = actor:hasBuff("abyss_lightless_well_immune")
    return base or immune, base and not immune
end

local function heightOf(actor)
    local w = actor:getWorld()
    return w and w.z or 0
end

function IceShot2SkillHandler:isHittable(target)
    if target == nil then return false, "no target" end
    if not target:isAlive() then return false, "target is dead" end
    if not target:isTargetable() then return false, "target not attackable" end
    if self.settings.handleVoidFog and self:getVoidFogState().immuneIds[target:getActorId()] then return false, "in void fog (immune)" end
    local me = Poe.getLocalPlayer()
    if math.abs(heightOf(target) - heightOf(me)) / Poe.CELL > self.settings.maxZDiff then return false, "z height difference too large" end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "out of range or no line of sight" end
    if self.settings.blockCheck and not Poe.hasLineOfSight(me:getLocation(), target:getLocation(), false) and self.settings.canFly then
        return false, "blocked by object"
    end
    return true, nil
end

function IceShot2SkillHandler:weightFor(distance, rarity)
    if not self.settings.radialDensity and not self.settings.rarityWeighting then return 1 end
    local weight = 0
    if self.settings.radialDensity then
        local third = self.settings.coneRange / 3
        if distance <= third then
            weight = weight + self.settings.closeWeight
        elseif distance <= third * 2 then
            weight = weight + self.settings.mediumWeight
        else
            weight = weight + self.settings.farWeight
        end
    end
    if self.settings.rarityWeighting then
        local key = RARITY_KEYS[rarity]
        if key then weight = weight + (self.settings["weight" .. key] or 0) end
    end
    return weight
end

function IceShot2SkillHandler:getSnapshot()
    return Poe.cached("iceshot2_snap:" .. tostring(self.item.uid), function()
        local pLoc = Poe.getLocalPlayer():getLocation()
        local immuneIds = self.settings.handleVoidFog and self:getFogTracking().immuneIds or {}
        local list = {}
        for _, monster in ipairs(Poe.getPotentialCombatTargets(math.max(self.settings.range, self.settings.coneRange) + 10)) do
            local loc = monster:getLocation()
            local dist = pLoc:getDistanceXY(loc)
            local rarity = monster:getRarity()
            list[#list + 1] = {
                actor = monster,
                loc = loc,
                dist = dist,
                angle = angleTo(pLoc, loc),
                weight = self:weightFor(dist, rarity),
                immune = immuneIds[monster:getActorId()] == true,
            }
        end
        return { pLoc = pLoc, list = list }
    end)
end

function IceShot2SkillHandler:scoreConeAtAngle(baseAngle)
    local half = math.rad(self.settings.coneAngle) / 2
    local score = 0
    for _, e in ipairs(self:getSnapshot().list) do
        if not e.immune and e.dist <= self.settings.coneRange and math.abs(normalizeAngle(e.angle - baseAngle)) <= half then
            score = score + e.weight
        end
    end
    return score
end

function IceShot2SkillHandler:updateFogTracking()
    local now = Poe.now()
    local pLoc = Poe.getLocalPlayer():getLocation()
    local seen = {}
    for _, monster in ipairs(Poe.getPotentialCombatTargets(self.settings.fogScanRadius)) do
        if monster:isAlive() and monster:getRarity() >= 2 then
            local loc = monster:getLocation()
            if pLoc:getDistanceXY(loc) <= self.settings.fogScanRadius then
                local id = monster:getActorId()
                local inFog, inside = scanVoidFog(monster)
                if inFog or self.fogTracked[id] ~= nil then
                    self.fogTracked[id] = { actor = monster, id = id, loc = loc, inFog = inFog, playerInside = inside == true, lastSeenTick = now }
                    seen[id] = true
                end
            end
        end
    end
    for id, t in pairs(self.fogTracked) do
        if not seen[id] and now - t.lastSeenTick > self.settings.fogTrackGraceMs then self.fogTracked[id] = nil end
    end
end

function IceShot2SkillHandler:getFogTracking()
    return Poe.cached("iceshot2_fog:" .. tostring(self.item.uid), function()
        self:updateFogTracking()
        local immuneIds, immuneLocs, playerInFog = {}, {}, false
        for id, t in pairs(self.fogTracked) do
            if t.inFog then
                immuneIds[id] = true
                immuneLocs[#immuneLocs + 1] = t.loc
                if t.playerInside then playerInFog = true end
            end
        end
        return { immuneIds = immuneIds, immuneLocs = immuneLocs, playerInFog = playerInFog }
    end)
end

function IceShot2SkillHandler:getVoidFogState()
    return Poe.cached("iceshot2_fogstate:" .. tostring(self.item.uid), function()
        local fog = self:getFogTracking()
        local lockedActor, lockedLoc, lockedImmune = nil, nil, false
        local t = self.lockedFogId and self.fogTracked[self.lockedFogId]
        if t then
            lockedActor, lockedLoc, lockedImmune = t.actor, t.loc, t.inFog == true
        else
            self.lockedFogId = nil
            local pLoc = Poe.getLocalPlayer():getLocation()
            local bestId, bestDist
            for id, tr in pairs(self.fogTracked) do
                if tr.inFog then
                    local d = pLoc:getDistanceXY(tr.loc)
                    if bestDist == nil or d < bestDist then bestId, bestDist = id, d end
                end
            end
            if bestId then
                self.lockedFogId = bestId
                local tr = self.fogTracked[bestId]
                lockedActor, lockedLoc, lockedImmune = tr.actor, tr.loc, true
            end
        end
        return {
            immuneIds = fog.immuneIds,
            immuneLocs = fog.immuneLocs,
            lockedActor = lockedActor,
            lockedLoc = lockedLoc,
            lockedImmune = lockedImmune,
            playerInFog = fog.playerInFog,
        }
    end)
end

function IceShot2SkillHandler:isAimIntoFog(aimAngle, pLoc, fogState)
    if fogState == nil or fogState.immuneLocs[1] == nil then return false end
    local half = math.rad(self.settings.fogAvoidAngle) / 2
    local aimEnd = gridPoint(pLoc, aimAngle, FOG_PROJECTILE_RANGE)
    for _, loc in ipairs(fogState.immuneLocs) do
        if math.abs(normalizeAngle(aimAngle - angleTo(pLoc, loc))) <= half then return true end
        if Poe.distanceToSegment(loc, pLoc, aimEnd) < self.settings.fogSafeRadius then return true end
    end
    return false
end

function IceShot2SkillHandler:isFogBreached(fogState, pLoc)
    local nearest = math.huge
    for _, loc in ipairs(fogState.immuneLocs) do nearest = math.min(nearest, pLoc:getDistanceXY(loc)) end
    if nearest < self.settings.fogSafeRadius then return true end
    return fogState.playerInFog and nearest <= self.settings.fogSafeRadius * 2
end

function IceShot2SkillHandler:getRankedConeTargets()
    return Poe.cached("iceshot2_ranked:" .. tostring(self.item.uid), function()
        local snap = self:getSnapshot()
        local fogState = self.settings.handleVoidFog and self:getVoidFogState() or nil
        local avoidFog = fogState ~= nil and fogState.immuneLocs[1] ~= nil
        local ranked = {}
        for _, e in ipairs(snap.list) do
            if self:isHittable(e.actor) and not (avoidFog and self:isAimIntoFog(e.angle, snap.pLoc, fogState)) then
                local score = self:scoreConeAtAngle(e.angle)
                if score > 0 then ranked[#ranked + 1] = { target = e.actor, score = score } end
            end
        end
        table.sort(ranked, function(a, b) return a.score > b.score end)
        return ranked
    end)
end

function IceShot2SkillHandler:getBestTargetUncached(target)
    local pLoc = self:getSnapshot().pLoc
    if self.settings.handleVoidFog then
        local fogState = self:getVoidFogState()
        if self:isFogBreached(fogState, pLoc) then return nil end
        if fogState.lockedActor ~= nil and not fogState.lockedImmune then return fogState.lockedActor end
    end
    if self.settings.conePriority then
        local ranked = self:getRankedConeTargets()
        if ranked[1] ~= nil then return ranked[1].target end
    end
    if target ~= nil and self:isHittable(target) then
        if self.settings.handleVoidFog then
            local fogState = self:getVoidFogState()
            if fogState.immuneLocs[1] ~= nil and self:isAimIntoFog(angleTo(pLoc, target:getLocation()), pLoc, fogState) then return nil end
        end
        return target
    end
    return nil
end

function IceShot2SkillHandler:getBestTarget(target)
    return Poe.cached("iceshot2_best:" .. tostring(self.item.uid), function()
        return self:getBestTargetUncached(target)
    end)
end

function IceShot2SkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:getBestTarget(target) == nil then return false, "no hittable target" end
    return true, nil
end

function IceShot2SkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly == true
end

function IceShot2SkillHandler:use(target, location)
    local best = self:getBestTarget(target)
    if best == nil and self.settings.handleVoidFog then return end
    self:super():use(best or target, location)
end

function IceShot2SkillHandler:shouldPreventMovement(target)
    if self:super():shouldPreventMovement(target) then
        return target ~= nil and self:isInRange(target, self.settings.range, true, self.settings.canFly)
    end
    return false
end

return IceShot2SkillHandler
