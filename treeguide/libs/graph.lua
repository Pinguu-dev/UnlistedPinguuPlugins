local Graph = { ready = false, node = {}, near = {}, start = {}, asc_start = {}, by_key = {}, asc_class = {}, count = 0 }

local FILE = "metadata/passiveskillgraph.psg"
local NODE_PARTS, EDGE_PARTS = 24, 10
local RADII = { 82, 162, 335, 493, 662, 846, 251, 1080, 1322 }
local BEND = math.pi / 14
local RETRY_MS = 3000

local step, tried_at = 0, -math.huge
local base_of, other_of, other_name = {}, {}, {}
local infos = {}

local function rows_of(query)
    local ok, rows = pcall(core.data.sql, query)
    return ok and type(rows) == "table" and rows or {}
end

local function clean(text)
    return (tostring(text or ""):gsub("%[([^%]|]*)|([^%]]*)%]", "%2"):gsub("[%[%]]", ""))
end

local function load_nodes(part)
    for _, r in ipairs(rows_of("select s.PassiveSkillGraphId as id, s.Id as key, n.x as x, n.y as y, n.grp as grp, n.orbit as orbit, n.group_x as gx, n.group_y as gy, s.Name as name, s.Icon_DDSFile as icon, s.IsAttribute as attribute, "
        .. "s.IsNotable as notable, s.IsKeystone as keystone, s.IsJewelSocket as jewel, s.Characters_count as start, s.IsFree as free, s.IsAscendancyStartingNode as first, a.Name as asc "
        .. "from game_passive_nodes n join gd_PassiveSkills s on s._row = n.PassiveSkillRow left join gd_Ascendancy a on a._row = s.Ascendancy "
        .. "where n.file = '" .. FILE .. "' and s.IsJustIcon = 0 and s.IsProxyPassive = 0 and n.grp % " .. NODE_PARTS .. " = " .. part)) do
        if not Graph.node[r.id] then
            Graph.node[r.id] = {
                id = r.id, x = r.x, y = r.y, grp = r.grp, orbit = r.orbit, gx = r.gx, gy = r.gy, name = clean(r.name), icon = r.icon, attribute = r.attribute == 1, asc = r.asc, free = r.free == 1,
                keystone = r.keystone == 1, notable = r.notable == 1, jewel = r.jewel == 1, start = (r.start or 0) > 0 or r.first == 1, big = r.keystone == 1 or r.notable == 1 or r.jewel == 1,
            }
            Graph.near[r.id] = {}
            Graph.by_key[r.key] = r.id
            Graph.count += 1
            if r.first == 1 and r.asc then Graph.asc_start[r.asc] = r.id end
        end
    end
end

local function load_edges(part)
    for _, r in ipairs(rows_of("select FromGraphId as a, ToGraphId as b, ArcOrbit as arc from game_passive_edges where file = '" .. FILE .. "' and idx % " .. EDGE_PARTS .. " = " .. part)) do
        local na, nb = Graph.near[r.a], Graph.near[r.b]
        if r.a ~= r.b and na and nb and not na[r.b] then
            local edge = { a = r.a, b = r.b, arc = r.arc }
            na[r.b], nb[r.a] = edge, edge
        end
    end
end

local function load_classes()
    for _, r in ipairs(rows_of("select p.PassiveSkillGraphId as id, c.Name as class from gd_PassiveSkills__Characters x join gd_PassiveSkills p on p._row = x._row join gd_Characters c on c._row = x.value")) do Graph.start[r.class] = r.id end
    for _, r in ipairs(rows_of("select a.Id as id, c.Name as class from gd_Ascendancy a join gd_Characters c on c._row = a.Character")) do Graph.asc_class[r.id] = r.class end
    for _, r in ipairs(rows_of("select o.owner_name as owner, b.PassiveSkillGraphId as base, n.PassiveSkillGraphId as other, n.Id as key, o.override_name as name from game_class_passive_overrides o "
        .. "join gd_PassiveSkills b on b.Id = o.skill_to_override_id join gd_PassiveSkills n on n.Id = o.override_id")) do
        if not Graph.node[r.other] then base_of[r.other], Graph.by_key[r.key] = r.base, r.base end
        other_of[r.owner .. r.base], other_name[r.owner .. r.base] = r.other, clean(r.name)
    end
end

function Graph.load(now)
    if Graph.ready or now - tried_at < RETRY_MS then return end
    if step < NODE_PARTS then load_nodes(step)
    elseif step < NODE_PARTS + EDGE_PARTS then load_edges(step - NODE_PARTS)
    else
        load_classes()
        Graph.ready = Graph.count > 0 and next(Graph.start) ~= nil
        if not Graph.ready then
            step, tried_at = -1, now
            Graph.node, Graph.near, Graph.count = {}, {}, 0
        end
    end
    step += 1
end

function Graph.base(id)
    return base_of[id] or id
end

function Graph.name(id, class)
    return other_name[(class or "") .. id] or Graph.node[id].name
end

function Graph.stats(id, class)
    local real = other_of[(class or "") .. id] or id
    if not infos[real] then
        local ok, info = pcall(core.passives.get_node, real)
        local lines = {}
        for _, text in ipairs(ok and type(info) == "table" and type(info.stats) == "table" and info.stats or {}) do
            for line in clean(text):gmatch("[^\n]+") do lines[#lines + 1] = line end
        end
        infos[real] = lines
    end
    return infos[real]
end

function Graph.known_stats(id, class)
    return infos[other_of[(class or "") .. id] or id]
end

function Graph.bend(edge)
    if edge.bend ~= nil then return edge.bend or nil end
    edge.bend = false
    local a, b = Graph.node[edge.a], Graph.node[edge.b]
    local dx, dy = b.x - a.x, b.y - a.y
    local far = math.sqrt(dx * dx + dy * dy)
    if far < 1 then return nil end
    local cx, cy
    if edge.arc == 0 then
        if a.grp ~= b.grp or a.orbit ~= b.orbit or a.orbit == 0 then return nil end
        cx, cy = a.gx, a.gy
    else
        local r = RADII[math.abs(edge.arc)]
        if not r or far >= r * 2 then return nil end
        local out = math.sqrt(r * r - far * far / 4) * (edge.arc > 0 and 1 or -1)
        cx, cy = a.x + dx / 2 + out * dy / far, a.y + dy / 2 - out * dx / far
    end
    local r = math.sqrt((a.x - cx) ^ 2 + (a.y - cy) ^ 2)
    local from, to = math.atan2(a.y - cy, a.x - cx), math.atan2(b.y - cy, b.x - cx)
    local turn = (to - from + math.pi) % (2 * math.pi) - math.pi
    local n = math.max(2, math.ceil(math.abs(turn) / BEND))
    local out = {}
    for i = 1, n - 1 do
        local t = from + turn * i / n
        local px, py = cx + r * math.cos(t) - a.x, cy + r * math.sin(t) - a.y
        out[#out + 1] = (px * dx + py * dy) / (far * far)
        out[#out + 1] = (py * dx - px * dy) / (far * far)
    end
    edge.bend = out
    return out
end

return Graph
