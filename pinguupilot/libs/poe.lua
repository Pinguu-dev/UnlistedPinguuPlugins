local Poe = {}

Poe.CELL = 250 / 23
Poe.ERarity = { White = 0, Magic = 1, Rare = 2, Unique = 3 }
Poe.RarityNames = { "White", "Magic", "Rare", "Unique" }

local RARITY_NUM = { normal = 0, magic = 1, rare = 2, unique = 3 }
local CULL = { [0] = 30, [1] = 20, [2] = 10, [3] = 5 }

local tick = { now = 0, me = nil, cache = {} }

function Poe.begin_tick(me, now)
    tick.now = now
    tick.me = me
    tick.cache = {}
end

function Poe.now()
    return tick.now
end

local function cached(key, fn)
    local v = tick.cache[key]
    if v == nil then
        v = fn()
        if v == nil then v = false end
        tick.cache[key] = v
    end
    return v or nil
end
Poe.cached = cached

local Loc = {}
Loc.__index = Loc

function Poe.Loc(x, y, z)
    return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, Loc)
end

function Loc:getDistanceXY(other)
    if not other then return math.huge end
    local ox = other.X or other.x or 0
    local oy = other.Y or other.y or 0
    local dx, dy = self.X - ox, self.Y - oy
    return math.sqrt(dx * dx + dy * dy)
end

function Loc:grid()
    return { x = math.floor(self.X + 0.5), y = math.floor(self.Y + 0.5) }
end

function Loc:toWorld()
    return core.nav.grid_to_world(self.X, self.Y)
end

function Loc:offset(dx, dy)
    return Poe.Loc(self.X + dx, self.Y + dy, self.Z)
end

function Loc:towards(other, distance)
    local dx, dy = (other.X or other.x) - self.X, (other.Y or other.y) - self.Y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1e-6 then return Poe.Loc(self.X, self.Y, self.Z) end
    return Poe.Loc(self.X + dx / len * distance, self.Y + dy / len * distance, self.Z)
end

function Poe.isLoc(v)
    return type(v) == "table" and getmetatable(v) == Loc
end

local function stat_variants(name)
    local single = name:gsub("%%%%", "%%")
    if single ~= name then return { name, single } end
    local double = name:gsub("%%", "%%%%")
    if double ~= name then return { name, double } end
    return { name }
end

function Poe.read_stat(map, name)
    if not map then return nil end
    for _, key in ipairs(stat_variants(name)) do
        local v = map[key]
        if v ~= nil then return v end
    end
    return nil
end

function Poe.entity_stat(entity, name)
    if not entity then return 0 end
    for _, key in ipairs(stat_variants(name)) do
        local v = entity:get_stat(key)
        if type(v) == "number" then return v end
    end
    return 0
end

local Buff = {}
Buff.__index = Buff
function Buff:getKey() return self.name end
function Buff:getCharges() return self.charges or 0 end
function Buff:getTimeLeft() return self.time_left or 0 end
function Buff:getTimeMax() return self.time_max or 0 end
function Buff:getAssociatedSkillId() return self.skill_key end

local Actor = {}
Actor.__index = Actor

function Poe.wrap(entity, row)
    if not entity then return nil end
    local a = setmetatable({ e = entity, row = row }, Actor)
    a.id = (row and row.id) or entity:get_id()
    return a
end

function Actor:getEntity() return self.e end
function Actor:getActorId() return self.id end

function Actor:getLocation()
    if self.row and self.row.x then return Poe.Loc(self.row.x, self.row.y) end
    local p = self.e:get_position()
    if not p then return Poe.Loc(0, 0) end
    return Poe.Loc(p.x, p.y)
end

function Actor:getWorld()
    return self.e:get_world_position()
end

function Actor:getDistanceToPlayer()
    if self.row and self.row.distance then return self.row.distance end
    return self.e:distance() or math.huge
end

function Actor:getRarity()
    local r = (self.row and self.row.rarity) or self.e:get_rarity()
    return RARITY_NUM[r or "normal"] or 0
end

function Actor:hasBuff(name)
    return self.e:has_buff(name) == true
end

function Actor:getBuffs()
    local out = {}
    for _, b in ipairs(self.e:get_buffs() or {}) do
        out[#out + 1] = setmetatable({ name = b.name, charges = b.charges, time_left = b.time_left, time_max = b.time_max, skill_key = b.skill_key }, Buff)
    end
    return out
end

function Actor:getBuffCharges(name)
    for _, b in ipairs(self.e:get_buffs() or {}) do
        if b.name == name then return b.charges or 0 end
    end
    return 0
end

function Actor:getBuffTimeLeft(name)
    for _, b in ipairs(self.e:get_buffs() or {}) do
        if b.name == name then return b.time_left or 0 end
    end
    return 0
end

function Actor:getObjectSize()
    local size = self.e:get_object_size()
    return (size and (size.footprint or size.size)) or 1
end

function Actor:isAlive()
    return self.e:is_alive() ~= false
end

function Actor:isAttackable()
    return self.e:is_targetable() == true and self.e:cannot_be_damaged() ~= true
end

function Actor:isTargetable()
    return self.e:is_targetable() ~= false
end

function Actor:isCurrentlyLiveObject()
    return self.e:is_valid() == true and self:isAlive()
end

function Actor:getHpPercentage()
    if self.row and self.row.health_percent then return self.row.health_percent end
    return self.e:get_health_percent() or 100
end

function Actor:isCullable()
    return self:getHpPercentage() <= (CULL[self:getRarity()] or 10)
end

function Actor:getStatValue(name)
    return Poe.entity_stat(self.e, name)
end

function Actor:getMetaPath()
    return self.e:get_path() or ""
end

function Actor:getAnimatedMetaPath()
    return self.e:get_animated_path() or ""
end

function Actor:isMoving()
    local a = self.e:get_action_state()
    return a ~= nil and a.moving == true
end

function Actor:getCloseAttackableEnemyCount(radius)
    local loc = self:getLocation()
    return core.combat.count_enemies({ x = loc.X, y = loc.Y }, radius or 20) or 0
end

function Actor:hasLineOfSightTo(loc, canFly)
    return Poe.hasLineOfSight(self:getLocation(), loc, canFly)
end

function Actor:getHp()
    return self.e:get_health() or 0
end

function Actor:getMaxHp()
    return self.e:get_max_health() or 0
end

function Actor:isHostile()
    return self.e:is_hostile() == true
end

function Actor:isMonster()
    return self.e:get_kind() == "monster"
end

local Player = setmetatable({}, { __index = Actor })
Player.__index = Player

function Poe.getLocalPlayer()
    local me = tick.me
    if not me then return nil end
    return cached("player", function()
        local p = setmetatable({ e = me }, Player)
        p.id = me:get_id()
        p.vitals = me:get_vitals() or {}
        return p
    end)
end

function Player:getHp() return (self.vitals.life or {}).current or 0 end
function Player:getMaxHp() return (self.vitals.life or {}).max or 0 end
function Player:getMp() return (self.vitals.mana or {}).current or 0 end
function Player:getMaxMp() return (self.vitals.mana or {}).max or 0 end
function Player:getEs() return (self.vitals.energy_shield or {}).current or 0 end
function Player:getMaxEs() return (self.vitals.energy_shield or {}).max or 0 end
function Player:getSpirit()
    local sp = self.vitals.spirit
    if sp then return sp.current or 0 end
    local s = core.spirit.get()
    return s and s.unreserved or 0
end

local function pct(cur, max)
    if not max or max <= 0 then return 100 end
    return cur * 100 / max
end
function Player:getHpPercentage() return pct(self:getHp(), self:getMaxHp()) end
function Player:getMpPercentage() return pct(self:getMp(), self:getMaxMp()) end
function Player:getEsPercentage() return pct(self:getEs(), self:getMaxEs()) end

function Player:getFrenzyCharges() return self:getStatValue("current_frenzy_charges") end
function Player:getPowerCharges() return self:getStatValue("current_power_charges") end
function Player:getEnduranceCharges() return self:getStatValue("current_endurance_charges") end

function Player:getStunPercentage()
    local st = self.e:get_stun()
    if not st or not st.max or st.max <= 0 then return 0 end
    return st.current * 100 / st.max
end

function Player:getDeployedObjects()
    return cached("deployed", function()
        local out = {}
        for _, row in ipairs(core.object_manager.get_deployed_objects() or {}) do
            if row.entity then
                local a = Poe.wrap(row.entity)
                a.deployed = row
                out[#out + 1] = a
            end
        end
        return out
    end)
end

function Player:getCurrentActionName()
    local a = self.e:get_action_state()
    local sk = a and a.skill
    return sk and (sk.active_skill_id or sk.granted_effect) or (a and a.action)
end

function Player:getShapeshiftForm()
    local f = core.shapeshift.get_form()
    if not f or not f.is_transformed then return nil end
    return f.form_name or f.form_id
end

function Poe.getCursorLocation()
    return cached("cursor", function()
        local c = core.input.get_cursor_world()
        if not c or not c.grid then return nil end
        return Poe.Loc(c.grid.x, c.grid.y)
    end)
end

function Poe.distanceToSegment(p, a, b)
    local abx, aby = b.X - a.X, b.Y - a.Y
    local len2 = abx * abx + aby * aby
    local t = 0
    if len2 > 0 then t = math.max(0, math.min(1, ((p.X - a.X) * abx + (p.Y - a.Y) * aby) / len2)) end
    local cx, cy = a.X + abx * t - p.X, a.Y + aby * t - p.Y
    return math.sqrt(cx * cx + cy * cy)
end

function Poe.getSkills()
    return cached("skills", function()
        return require("snapshot").skills() or {}
    end)
end

function Poe.findSkill(id)
    for _, row in ipairs(Poe.getSkills()) do
        if row.id == id then return row end
    end
    return nil
end

function Poe.skillStat(id, name)
    local row = Poe.findSkill(id)
    local key = row and (row.skill_key or row.instance_id)
    if not key then return 0 end
    local map = cached("stats:" .. tostring(key), function()
        return core.skill_book.get_skill_stats(key)
    end)
    local v = Poe.read_stat(map, name)
    return type(v) == "number" and v or 0
end

local weapon_set = { at = -math.huge, value = nil }

function Poe.setActiveWeaponSet(value)
    weapon_set.override = value
end

function Poe.rawWeaponSet()
    local now = core.get_update_time()
    if now - weapon_set.at > 250 then
        weapon_set.at = now
        weapon_set.value = core.weapon_sets.get_active()
    end
    return weapon_set.value
end

function Poe.activeWeaponSet()
    if weapon_set.override then return weapon_set.override end
    local now = core.get_update_time()
    if now - weapon_set.at > 250 then
        weapon_set.at = now
        weapon_set.value = core.weapon_sets.get_active()
    end
    return weapon_set.value
end

function Poe.isHideout()
    return cached("hideout", function()
        local area = core.object_manager.get_current_area()
        return area ~= nil and area:is_hideout() == true
    end)
end

function Poe.isInDanger(loc)
    local d = core.nav.get_danger({ x = loc.X, y = loc.Y })
    return d ~= nil and d.in_danger == true
end

function Poe.isSegmentSafe(from, to)
    local steps = math.max(1, math.floor(from:getDistanceXY(to) / 3))
    for i = 0, steps do
        local t = i / steps
        if Poe.isInDanger(Poe.Loc(from.X + (to.X - from.X) * t, from.Y + (to.Y - from.Y) * t)) then return false end
    end
    return true
end

function Poe.hasLineOfSight(from, to, canFly)
    local ray = core.nav.raycast({ x = from.X, y = from.Y }, { x = to.X or to.x, y = to.Y or to.y }, { layer = canFly == false and "walk" or "projectile" })
    return not ray or not ray.blocked
end

function Poe.edge(fx, fy, tx, ty, size)
    if not size or size < 8 then return tx, ty end
    local d = math.sqrt((tx - fx) ^ 2 + (ty - fy) ^ 2)
    if d <= size then return fx, fy end
    return math.floor(tx + (fx - tx) * size / d + 0.5), math.floor(ty + (fy - ty) * size / d + 0.5)
end

function Poe.raycast(from, to, canFly)
    local ray = core.nav.raycast({ x = from.X, y = from.Y }, { x = to.X or to.x, y = to.Y or to.y }, { layer = canFly == false and "walk" or "projectile" })
    if ray and ray.blocked and ray.hit then return true, Poe.Loc(ray.hit.x, ray.hit.y) end
    return false, nil
end

function Poe.getPotentialCombatTargets(range)
    return cached("targets:" .. tostring(range or 120), function()
        local out = {}
        for _, row in ipairs(require("snapshot").threats{ range = range or 120, limit = 60 } or {}) do
            if row.entity and row.targetable ~= false and row.entity:cannot_be_damaged() ~= true then out[#out + 1] = Poe.wrap(row.entity, row) end
        end
        return out
    end)
end

local function wrap_list(list)
    local out = {}
    for _, e in ipairs(list or {}) do out[#out + 1] = Poe.wrap(e) end
    return out
end

function Poe.getActorsByMetaPath(path)
    return cached("path:" .. path, function()
        return wrap_list(core.object_manager.get_entities{ path_prefix = path })
    end)
end

function Poe.getActorsByPathContains(part)
    return cached("pathc:" .. part, function()
        return wrap_list(core.object_manager.get_entities{ path_contains = part })
    end)
end

function Poe.getActorsByAnimatedMetaPath(ao)
    return cached("ao:" .. ao, function()
        return wrap_list(core.object_manager.get_entities{ ao_path = ao })
    end)
end

function Poe.getActorsByAnimatedContains(part)
    return cached("aoc:" .. part, function()
        return wrap_list(core.object_manager.get_entities{ ao_contains = part })
    end)
end

function Poe.getUseableCorpses(range)
    return cached("corpses:" .. tostring(range or 80), function()
        return wrap_list(core.combat.get_corpses{ max_distance = range or 80 })
    end)
end

function Poe.countEnemiesAround(loc, radius)
    return core.combat.count_enemies({ x = loc.X, y = loc.Y }, radius or 20) or 0
end

function Poe.getEnemiesAround(loc, radius, range)
    local out = {}
    for _, t in ipairs(Poe.getPotentialCombatTargets(range or 120)) do
        if t:getLocation():getDistanceXY(loc) <= radius then out[#out + 1] = t end
    end
    return out
end

return Poe
