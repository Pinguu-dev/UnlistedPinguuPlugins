local SkillHandler = require("handler")
local State = require("handlers.custom.evistate")
local Poe = SkillHandler.Poe

local function on_fire(actor)
    local ok, states = pcall(actor.e.get_state_machine, actor.e)
    return ok and type(states) == "table" and states.on_fire == 1
end

local FIRE = {
    mode = "ignited ground", animation = "loop",
    meta = "Metadata/Effects/Spells/ground_effects/VisibleServerGroundEffect",
    ao = "Metadata/Effects/Spells/grd_Zones/grd_Burning01.ao",
}
local OIL = {
    mode = "ignited oil", animation = "loop", verify = on_fire,
    meta = "Metadata/Effects/Spells/crossbow_oilgrenade/OilGround",
    ao = "Metadata/Effects/Spells/crossbow_oilgrenade/grd_Oil.ao",
}
local CURSE = {
    mode = "curse circle", animation = "start",
    meta = "Metadata/Monsters/CurseZones/CurseZoneBase",
    ao = "Metadata/Effects/Spells/curses_02/area/elemental_weakness_aoe_doom.ao",
}
local TORNADO_AO = "Metadata/Effects/Spells/druid_tornado/tornado_main.ao"
local TORNADO_META = "Metadata/Monsters/Daemon/StormDaemonPlayer/GenericStormDaemon"
local PENDING_MS = 1000

local H = SkillHandler:extend()

H.shortName = "[S] Tornado"
H.description = "Casts on burning ground or burning oil near the target, so the Tornado picks up the fire. Can also use the circle of Elemental Weakness when nothing burns."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "tornado"
end)

H.settings = {
    range = 60,
    maxTornados = 0,
    curseFallback = false,
}

H.settingLabels = {
    range = "Cast range (up to 120)",
    maxTornados = "Tornado limit (0 = from the skill, up to 4)",
    curseFallback = "Elemental Weakness circle when nothing burns",
}

local function of_kind(actor, meta)
    local path = actor:getMetaPath()
    return path == meta or path:sub(1, #meta + 1) == meta .. "@"
end

local function playing(actor)
    local a = State.animation(actor)
    return a and a.name
end

local function area_radius(self)
    return self:getStat("active_skill_area_of_effect_radius") * 10 / Poe.CELL
end

local function count_tornados(center, radius, range)
    local n = 0
    for _, actor in ipairs(Poe.getActorsByAnimatedMetaPath(TORNADO_AO)) do
        if actor.e:is_valid() == true and of_kind(actor, TORNADO_META) and (actor:getDistanceToPlayer() <= range or actor:getLocation():getDistanceXY(center) <= radius) then
            local name = playing(actor)
            if name == nil or name == "animate" or name == "animate_fire" then n += 1 end
        end
    end
    return n
end

local function nearest(self, source, center, radius)
    local range = math.min(self.settings.range or 60, 120)
    local spot, distance = nil, math.huge
    for _, actor in ipairs(Poe.getActorsByAnimatedMetaPath(source.ao)) do
        local point = actor:getLocation()
        local d = point:getDistanceXY(center)
        if d <= radius and d < distance and actor.e:is_valid() == true and of_kind(actor, source.meta) and playing(actor) == source.animation
            and (not source.verify or source.verify(actor)) and self:isInRange(point, range, true, true) then
            spot, distance = point, d
        end
    end
    return spot, distance
end

function H:selectSpot(target)
    local now, paused = State.combatTime()
    if paused then return nil, "paused" end
    if not Poe.getLocalPlayer() then return nil, "no live player" end
    if not target or not target:isCurrentlyLiveObject() or not target:isHostile() or not target:isAttackable() then return nil, "no enemy" end
    if self:isCurrentAction() then return nil, "casting" end
    if self._until and self._area == State.area() and now < self._until then return nil, "requested" end
    local ok, why = self:baseCanUse(target)
    if not ok then return nil, why end
    if self:isChannelingSkill() then return nil, "disable force channelling" end
    local center, radius = target:getLocation(), area_radius(self)
    if radius <= 0 then return nil, "no Tornado radius" end
    local manual = math.floor(self.settings.maxTornados or 0)
    self._limit = manual > 0 and math.min(manual, 4) or math.max(1, self:getStat("virtual_number_of_tornados_allowed"))
    self._active = count_tornados(center, radius, self.settings.range or 60)
    if self._active >= self._limit then return nil, "Tornado limit" end
    local spot, distance = nearest(self, FIRE, center, radius)
    local oil, oil_distance = nearest(self, OIL, center, radius)
    local mode = FIRE.mode
    if oil and oil_distance < distance then spot, mode = oil, OIL.mode end
    if spot then return spot, mode end
    if self.settings.curseFallback ~= true then return nil, "no reachable fire" end
    spot = nearest(self, CURSE, center, radius)
    if not spot then return nil, "no reachable fire or circle" end
    return spot, CURSE.mode
end

function H:canUse(target)
    local spot, why = self:selectSpot(target)
    if not spot then return false, why end
    return true, nil
end

function H:onUse()
    SkillHandler.onUse(self)
    self._area = State.area()
    self._until = State.combatTime() + math.max(PENDING_MS, self:calculateAnimationDuration() * 2)
end

function H:use(target, location)
    local spot, mode = self:selectSpot(target)
    if not spot then return end
    self._mode = mode
    self:super():use(nil, spot)
end

function H:debugText()
    return ("Tornados %d/%d | last aim: %s"):format(self._active or 0, self._limit or 0, self._mode or "none")
end

return H
