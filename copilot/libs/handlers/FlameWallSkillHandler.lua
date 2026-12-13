local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local FLAME_WALL_DEBUFF = "firewall_debuff"
local FLAME_WALL_METAPATH = "Metadata/Monsters/Anomalies/Firewall"
local FLAME_WALL_SIZE_ADDITION = 2
local GROUND_SERVER_EFFECT_METAPATH = "Metadata/Effects/Spells/ground_effects/VisibleServerGroundEffect"
local GAS_CLOUD_AO = "Metadata/Effects/Spells/crossbow_toxic_grenade/toxic_cloud.ao"

local FlameWallSkillHandler = SkillHandler:extend()

FlameWallSkillHandler.shortName = "Flame Wall"
FlameWallSkillHandler.description = "DPS: wall on the target. Wall: between you and the target for fire projectiles (give it a higher priority than the main skill). GasClouds: ignites gas clouds."

FlameWallSkillHandler:setCanHandle(function(info)
    return info.id == "firewall"
end)

FlameWallSkillHandler.settings = {
    range = 40,
    canFly = true,
    minDistancePlayer = 10,
    minDistanceTarget = 10,
    offsetMultiplier = 0.5,
    useMode = "DPS",
    isCircle = false,
    gasCloudMode = "Clear",
    gasCloudRadius = 14,
}
FlameWallSkillHandler.settingOptions = {
    useMode = { "DPS", "Wall", "GasClouds" },
    gasCloudMode = { "Clear", "Target" },
}

local function segment_distance(p, a, b)
    local abx, aby = b.X - a.X, b.Y - a.Y
    local len2 = abx * abx + aby * aby
    local t = 0
    if len2 > 0 then t = math.max(0, math.min(1, ((p.X - a.X) * abx + (p.Y - a.Y) * aby) / len2)) end
    local cx, cy = a.X + abx * t, a.Y + aby * t
    return math.sqrt((p.X - cx) ^ 2 + (p.Y - cy) ^ 2)
end

local function walkable(x, y)
    local area = core.object_manager.get_current_area()
    local terrain = area and Poe.cached("terrain", function() return area:get_terrain() end)
    return terrain == nil or terrain.is_walkable(math.floor(x), math.floor(y))
end

local function gas_clouds()
    return Poe.cached("gasclouds", function()
        local out = {}
        for _, actor in ipairs(Poe.getActorsByMetaPath(GROUND_SERVER_EFFECT_METAPATH)) do
            if actor:getAnimatedMetaPath() == GAS_CLOUD_AO then out[#out + 1] = actor end
        end
        return out
    end) or {}
end

function FlameWallSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.useMode == "DPS" then
        if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "out of range" end
        if target:hasBuff(FLAME_WALL_DEBUFF) then return false, "target is inside Flame Wall already" end
        return true, nil
    end
    if self.settings.useMode == "Wall" then
        if self:haveCoveringFlameWall(target) then return false, "already have a Flame Wall" end
        return true, nil
    end
    if self.settings.useMode == "GasClouds" then
        if self:getTargetGasCloud(target) == nil then return false, "no gas cloud" end
        return true, nil
    end
    return true, nil
end

function FlameWallSkillHandler:fixupTargetsDPS(target, location)
    if not self.settings.isCircle then return target, location end
    local me = Poe.getLocalPlayer()
    local pLoc = me:getLocation()
    local tLoc = location or (target and target:getLocation())
    if not tLoc then return target, location end
    local best, bestDist = nil, math.huge
    for angle = 0, 360, 10 do
        local loc = Poe.Loc(tLoc.X + math.cos(math.rad(angle)) * 21, tLoc.Y + math.sin(math.rad(angle)) * 21)
        if walkable(loc.X, loc.Y) and loc:getDistanceXY(pLoc) <= self.settings.range and me:hasLineOfSightTo(loc, true) then
            local d = loc:getDistanceXY(pLoc)
            if d < bestDist then best, bestDist = loc, d end
        end
    end
    if best then return nil, best end
    return target, location
end

function FlameWallSkillHandler:use(target, location)
    if self.settings.useMode == "DPS" then
        target, location = self:fixupTargetsDPS(target, location)
        return self:super():use(target, location)
    end
    if self.settings.useMode == "Wall" then
        location = location or (target and target:getLocation())
        if location == nil then return end
        local pLoc = Poe.getLocalPlayer():getLocation()
        local distance = location:getDistanceXY(pLoc)
        local offset = distance * self.settings.offsetMultiplier
        if distance > self.settings.minDistancePlayer + self.settings.minDistanceTarget then
            offset = math.max(self.settings.minDistancePlayer, math.min(distance - self.settings.minDistanceTarget, offset))
        end
        offset = math.min(offset, self.settings.range)
        return self:super():use(nil, pLoc:towards(location, offset))
    end
    if self.settings.useMode == "GasClouds" then
        local cloudTarget = self:getTargetGasCloud(target)
        if cloudTarget then self:super():use(nil, cloudTarget:getLocation()) end
    end
end

function FlameWallSkillHandler:haveCoveringFlameWall(target)
    local from = Poe.getLocalPlayer():getLocation()
    local to = target:getLocation()
    for _, wall in ipairs(Poe.getActorsByMetaPath(FLAME_WALL_METAPATH)) do
        if segment_distance(wall:getLocation(), from, to) <= wall:getObjectSize() + FLAME_WALL_SIZE_ADDITION then return true end
    end
    return false
end

function FlameWallSkillHandler:isValidGasCloud(cloud)
    if not self:isInRange(cloud, self.settings.range, true, true) then return false end
    local loc = cloud:getLocation()
    for _, mob in ipairs(Poe.getPotentialCombatTargets(self.settings.range + self.settings.gasCloudRadius)) do
        if mob:hasBuff("ignited") and mob:getLocation():getDistanceXY(loc) <= self.settings.gasCloudRadius then return false end
    end
    return true
end

function FlameWallSkillHandler:getIgniteTargetInsideGasCloud(cloud)
    local loc = cloud:getLocation()
    for _, mob in ipairs(Poe.getPotentialCombatTargets(self.settings.range + self.settings.gasCloudRadius)) do
        if mob:getLocation():getDistanceXY(loc) <= self.settings.gasCloudRadius then return mob end
    end
    return nil
end

function FlameWallSkillHandler:getTargetGasCloud(target)
    for _, cloud in ipairs(gas_clouds()) do
        local near = false
        if self.settings.gasCloudMode == "Clear" then
            near = cloud:getCloseAttackableEnemyCount(self.settings.gasCloudRadius) > 0
        elseif target ~= nil then
            near = cloud:getLocation():getDistanceXY(target:getLocation()) <= self.settings.gasCloudRadius
        end
        if near and self:isValidGasCloud(cloud) then
            local ignite = self:getIgniteTargetInsideGasCloud(cloud)
            if ignite then return ignite end
        end
    end
    return nil
end

function FlameWallSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

return FlameWallSkillHandler
