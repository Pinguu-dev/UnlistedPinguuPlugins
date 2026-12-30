local Shim = { dry = false, loose = false, asking = false, broken = false, turn = nil }

local NONE = 0 / 0

local V = {}
V.__index = V

local function Vector3(x, y, z)
    return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, V)
end

V.__add = function(a, b) return Vector3(a.X + b.X, a.Y + b.Y, (a.Z or 0) + (b.Z or 0)) end
V.__sub = function(a, b) return Vector3(a.X - b.X, a.Y - b.Y, (a.Z or 0) - (b.Z or 0)) end
V.__mul = function(a, b)
    if type(a) == "number" then return Vector3(b.X * a, b.Y * a, (b.Z or 0) * a) end
    if type(b) == "number" then return Vector3(a.X * b, a.Y * b, (a.Z or 0) * b) end
    return Vector3(a.X * b.X, a.Y * b.Y, (a.Z or 0) * (b.Z or 0))
end
V.__div = function(a, b) return Vector3(a.X / b, a.Y / b, (a.Z or 0) / b) end
V.__unm = function(a) return Vector3(-a.X, -a.Y, -(a.Z or 0)) end
V.__eq = function(a, b) return a.X == b.X and a.Y == b.Y and (a.Z or 0) == (b.Z or 0) end

function V:getRotatedZ(r)
    local c, s = math.cos(r), math.sin(r)
    return Vector3(self.X * c - self.Y * s, self.X * s + self.Y * c, self.Z)
end

function V:length()
    return math.sqrt(self.X * self.X + self.Y * self.Y)
end

function V:normalize()
    local l = self:length()
    if l == 0 then return Vector3(0, 0, 0) end
    return Vector3(self.X / l, self.Y / l, 0)
end

function V:onlyXY()
    return Vector3(self.X, self.Y, 0)
end

function V:getDirectionVector(o)
    return (o - self):onlyXY():normalize()
end

function V:getDistanceXY(o)
    local dx, dy = o.X - self.X, o.Y - self.Y
    return math.sqrt(dx * dx + dy * dy)
end
V.getDistance = V.getDistanceXY

function V:round()
    return Vector3(math.floor(self.X + 0.5), math.floor(self.Y + 0.5), self.Z)
end

Shim.Vector3 = Vector3

local PolygonsXY = {}

function PolygonsXY.Circle(center, radius, segments)
	if radius == 0 then
		return {
			center
		}
	end

	local points = {}

	for r = 0, 360, 360 / segments do
		table.insert(points, center + Vector3(radius, 0, 0):getRotatedZ(math.rad(r)))
	end

	return points
end

function PolygonsXY.Cone(center, destination, angle, segments)
	if center == destination then
		return {
			center
		}
	end

	if angle == 0 then
		return {
			center,
			destination
		}
	end

	local direction = destination - center
	local segments = math.max(math.ceil(angle / (360 / segments)), 2)
	local points = {
		center
	}

	for i = 0, segments do
		table.insert(points, center + direction:getRotatedZ(math.rad(-angle / 2 + angle * i / segments)))
	end

	return points
end

function PolygonsXY.ConeMinWidth(center, destination, angle, segments, minWidth)
	if center == destination then
		return {
			center
		}
	end

	if angle == 0 then
		return PolygonsXY.Rectangle(center, destination, minWidth)
	end

	local direction = destination - center
	local segments = math.max(math.ceil(angle / (360 / segments)), 2)
	local left = center + direction:getRotatedZ(math.pi / 2):normalize() * (minWidth / 2)
	local right = center + direction:getRotatedZ(-math.pi / 2):normalize() * (minWidth / 2)
	local points = {
		left + direction:getRotatedZ(math.rad(angle / 2)),
		left,
		right,
		right + direction:getRotatedZ(math.rad(-angle / 2))
	}

	for i = 0, segments do
		table.insert(points, center + direction:getRotatedZ(math.rad(-angle / 2 + angle * i / segments)))
	end

	return points
end

function PolygonsXY.Rectangle(origin, destination, width)
	if origin == destination then
		return {
			origin
		}
	end

	if width == 0 then
		return {
			origin,
			destination
		}
	end

	local direction = origin:onlyXY():getDirectionVector(destination:onlyXY())

	return {
		origin + direction:getRotatedZ(math.pi / 2) * (width / 2),
		origin + direction:getRotatedZ(-math.pi / 2) * (width / 2),
		destination + direction:getRotatedZ(-math.pi / 2) * (width / 2),
		destination + direction:getRotatedZ(math.pi / 2) * (width / 2)
	}
end

function PolygonsXY.Pill(origin, destination, radius, segments)
	if origin == destination then
		return PolygonsXY.Circle(origin, radius, segments)
	end

	if radius == 0 then
		return {
			origin,
			destination
		}
	end

	local direction = origin:onlyXY():getDirectionVector(destination:onlyXY())
	local points = {}

	for r = 90, 270, 180 / segments do
		table.insert(points, origin + direction:getRotatedZ(math.rad(r)) * radius)
	end

	for r = -90, 90, 180 / segments do
		table.insert(points, destination + direction:getRotatedZ(math.rad(r)) * radius)
	end

	return points
end

function PolygonsXY.Donut(center, innerRadius, outerRadius, segments)
	if innerRadius == 0 then
		return PolygonsXY.Circle(center, outerRadius, segments)
	end

	if innerRadius == outerRadius then
		return {}
	end

	local points = {}

	for r = 0, 360, 360 / segments do
		table.insert(points, center + Vector3(outerRadius, 0, 0):getRotatedZ(math.rad(r)))
	end

	for r = 360, 0, -360 / segments do
		table.insert(points, center + Vector3(innerRadius, 0, 0):getRotatedZ(math.rad(r)))
	end

	return points
end

local function xy(v) return { x = v.X, y = v.Y } end

local PRIMS = {
    Circle = function(c, r) return { kind = "circle", x = c.X, y = c.Y, radius = r } end,
    Cone = function(c, d, a)
        local dx, dy = d.X - c.X, d.Y - c.Y
        return { kind = "sector", x = c.X, y = c.Y, inner = 0, outer = math.sqrt(dx * dx + dy * dy), mid = math.atan2(dy, dx), half = math.rad(a) / 2 }
    end,
    Rectangle = function(a, b, w) return { kind = "box", from = xy(a), to = xy(b), width = w } end,
    Pill = function(a, b, r) return { kind = "pill", from = xy(a), to = xy(b), radius = r } end,
    Donut = function(c, i, o) return { kind = "ring", x = c.X, y = c.Y, inner = i, outer = o } end,
}

for name, prim in pairs(PRIMS) do
    local build = PolygonsXY[name]
    PolygonsXY[name] = function(a, b, c, d)
        local points = build(a, b, c, d)
        if #points >= 3 and not points.prim then points.prim = prim(a, b, c) end
        return points
    end
end

Shim.PolygonsXY = PolygonsXY

local A = {}
A.__index = A

local function wrap(e, ao)
    if not e then return nil end
    return setmetatable({ e = e, ao = ao }, A)
end
Shim.wrap = wrap

function A:getLocation()
    if not self.loc then
        local ok, q = pcall(self.e.get_position, self.e)
        if ok and q then
            self.loc = Vector3(q.x, q.y, 0)
        else
            self.loc = Vector3(NONE, NONE, 0)
            Shim.broken = true
        end
    end
    return self.loc
end

function A:getActorId()
    local ok, id = pcall(self.e.get_id, self.e)
    return ok and id or 0
end

function A:getRotation()
    if self.rot == nil then
        local ok, f = pcall(self.e.get_facing, self.e)
        self.rot = ok and type(f) == "table" and f.radians or NONE
        if self.rot ~= self.rot then Shim.broken = true end
    end
    return self.rot
end

function A:getCurrentAnimation()
    if self.anim == nil then
        local ok, an, why = pcall(self.e.get_animation, self.e)
        if ok and type(an) == "table" then
            self.anim = { name = an.name or "", position = an.position_s or 0, length = an.clip_duration_s, rate = (an.speed or 1) * (an.global_speed or 1), active = an.active == true }
        else
            self.anim = false
            if tostring(why):find("read_failed", 1, true) then Shim.broken = true end
        end
    end
    return self.anim or nil
end

function A:getCurrentAnimationName()
    local an = self:getCurrentAnimation()
    return an and an.name or ""
end

function A:actionState()
    if self.act == nil then
        local ok, st, why = pcall(self.e.get_action_state, self.e)
        self.act = ok and type(st) == "table" and st or false
        if not self.act and tostring(why):find("read_failed", 1, true) then Shim.broken = true end
    end
    return self.act or nil
end

function A:getCurrentAction()
    local st = self:actionState()
    if not st or not st.busy then
        if not Shim.dry then return nil end
        st = {}
    end
    local actor = self
    local skill = st.skill
    return {
        getDestinationLocation = function()
            local t = st.target_pos or st.alt_target_pos
            if t then return Vector3(t.x, t.y, 0) end
            if Shim.dry then return actor:getLocation() + Vector3(0, -30, 0) end
            return Vector3(NONE, NONE, 0)
        end,
        getSkill = function()
            if not skill then return nil end
            return {
                getGrantedEffectsPerLevel = function()
                    return {
                        getGrantedEffect = function()
                            return { getId = function() return skill.granted_effect end }
                        end,
                    }
                end,
            }
        end,
    }
end

function A:goal()
    if self.dest == nil then
        local ok, d = pcall(self.e.get_destination, self.e)
        self.dest = ok and type(d) == "table" and d.x and Vector3(d.x, d.y, 0) or false
    end
    return self.dest or nil
end

function A:getDestination()
    local d = self:goal()
    if d then return d end
    if Shim.loose then return self:getLocation() end
    if Shim.dry then return self:getLocation() + Vector3(0, -30, 0) end
    local st = self:actionState()
    local t = st and st.busy and (st.target_pos or st.alt_target_pos)
    return t and Vector3(t.x, t.y, 0) or Vector3(NONE, NONE, 0)
end

function A:isCurrentlyLiveObject()
    if self.live == nil then
        local ok, v = pcall(self.e.is_valid, self.e)
        self.live = ok and v ~= false
    end
    return self.live
end

function A:getStateValueMap()
    if self.sm == nil then
        local ok, sm, why = pcall(self.e.get_state_machine, self.e)
        self.sm = ok and type(sm) == "table" and sm or {}
        self.stateless = not ok or type(sm) ~= "table"
        if self.stateless and (not ok or tostring(why):find("read_failed", 1, true)) then Shim.broken = true end
    end
    return self.sm
end

function A:getStateValue(key)
    return self:getStateValueMap()[key]
end

function A:getParent()
    if self.parent == nil then
        local ok, p = pcall(self.e.get_parent, self.e)
        self.parent = ok and p and wrap(p) or false
    end
    return self.parent or nil
end

function A:getStatValue(id)
    local stats = self.stats
    if not stats then
        stats = {}
        self.stats = stats
    end
    if stats[id] == nil then
        local ok, v = pcall(self.e.get_stat, self.e, id)
        stats[id] = ok and v or 0
    end
    return stats[id]
end

function A:isMoving()
    local st = self:actionState()
    return st ~= nil and st.moving == true
end

function A:isAttacking()
    local st = self:actionState()
    return st ~= nil and st.attacking == true
end

function A:isAttackable()
    if self.attackable == nil then
        local ok, v = pcall(self.e.is_targetable, self.e)
        self.attackable = ok and v == true
    end
    return self.attackable
end

function A:isAlive()
    if self.alive == nil then
        local ok, v = pcall(self.e.is_alive, self.e)
        self.alive = ok and v == true
    end
    return self.alive
end

function A:getHealthPercent()
    if self.health == nil then
        local ok, v = pcall(self.e.get_health_percent, self.e)
        self.health = ok and tonumber(v) or 100
    end
    return self.health
end

function A:isHostile()
    local ok, v = pcall(self.e.is_hostile, self.e)
    return ok and v ~= false
end

function A:getCurrentDamagePattern()
    local ok, d = pcall(self.e.get_damage_pattern, self.e)
    return ok and type(d) == "table" and d or nil
end

function A:getAnimatedMetaPath()
    if self.ao then return self.ao end
    local ok, p = pcall(self.e.get_animated_path, self.e)
    return ok and p or nil
end

local listed, listed_turn = {}, nil

local function by_ao(ao)
    if Shim.dry then return {} end
    if Shim.turn ~= listed_turn then listed, listed_turn = {}, Shim.turn end
    local out = Shim.turn and listed[ao]
    if out then return out end
    out = {}
    for _, e in ipairs(core.object_manager.get_entities({ ao_path = ao, max_distance = 250 }) or {}) do out[#out + 1] = wrap(e, ao) end
    listed[ao] = out
    return out
end

local function by_path(path)
    local out = {}
    if Shim.dry then return out end
    for _, e in ipairs(core.object_manager.get_entities({ path_prefix = path, max_distance = 250 }) or {}) do
        local p = tostring(e:get_path() or "")
        if p == path or p:sub(1, #path + 1) == path .. "@" then out[#out + 1] = wrap(e) end
    end
    return out
end

Shim.Infinity = {
    PoE2 = {
        getActorsByAnimatedMetaPath = by_ao,
        getActorsByMetaPath = by_path,
        Files = { Stats = { getByKey = function(_, key) return { Id = key } end } },
    },
}

local registry = {}
Shim.registry = registry

local CP = {}
CP.__index = CP

local function CustomPatterns(name)
    return setmetatable({ name = name, aoMapping = registry }, CP)
end

function CP:add(ao, cb)
    if type(cb) == "table" then cb = cb.fn end
    if type(cb) == "function" then registry[ao] = { group = self.name, fn = cb } end
end

function CP:duplicate(original, copy)
    self:add(copy, registry[original])
end

Shim.CustomPatterns = CustomPatterns

local function known(p)
    return p.x == p.x and p.y == p.y
end

local function whole(s)
    if s.points then
        for _, p in ipairs(s.points) do
            if not known(p) then return false end
        end
        return true
    end
    if s.from then return known(s.from) and known(s.to) end
    return known(s) and (s.mid == nil or s.mid == s.mid)
end

function Shim.query(out)
    local q = {}
    local function put(high, id, s)
        if not whole(s) then return end
        s.high, s.owner = high == true, id
        out[#out + 1] = s
    end
    q.addPolygon = function(high, id, _, points)
        if not points then return end
        if points.prim then
            put(high, id, points.prim)
            return
        end
        local list = {}
        for _, p in ipairs(points) do list[#list + 1] = { x = p.X, y = p.Y } end
        if #list >= 3 then
            put(high, id, { kind = "polygon", points = list })
        elseif #list == 2 then
            put(high, id, { kind = "box", from = list[1], to = list[2], width = 4 })
        elseif #list == 1 then
            put(high, id, { kind = "circle", x = list[1].x, y = list[1].y, radius = 4 })
        end
    end
    q.addCircle = function(high, id, _, loc, radius)
        if loc and radius and radius > 0 then put(high, id, { kind = "circle", x = loc.X, y = loc.Y, radius = radius }) end
    end
    q.addBox = function(high, id, _, from, to, width)
        if not from or not to then return end
        if from == to then
            q.addCircle(high, id, nil, from, (width or 4) / 2)
            return
        end
        put(high, id, { kind = "box", from = { x = from.X, y = from.Y }, to = { x = to.X, y = to.Y }, width = width or 4 })
    end
    return q
end

return Shim
